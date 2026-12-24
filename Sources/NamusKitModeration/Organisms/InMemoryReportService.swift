import Foundation

/// An operator's report desk that lives in memory, for tests and previews: it answers as an operator would, keeps its
/// own copy of each ticket, moves the tickets as a test or preview scripts it, and fails a kind of call as scripted.
///
/// ```swift
/// let service = InMemoryReportService(catalogue: catalogue, now: { clock.date })
/// let desk = ReportDesk(service: service, catalogueSource: { catalogue }, store: InMemoryFileStore())
/// let updates = await service.updates()
/// Task { for await update in updates { await desk.receive(update) } }
///
/// try await desk.start()
/// let ticket = try await desk.file(report)
/// try await service.move(ticket.number, to: .acknowledged, dueDate: tomorrow)
/// await service.setError(.rateLimited(retryAfter: .seconds(30)), for: .file)
/// ```
///
/// It behaves like this:
///
/// - **Reports, once each.** A report for a reason the catalogue lists for its subject's kind is kept, and answered
///   with its number as ``ReportTicket/State/sent``, dated by its clock, with the report's digest as recorded. A report
///   filed again by its identifier gets the same answer and is kept once. One for a reason the catalogue doesn't list
///   for its kind is ``ModerationError/unknownReason``.
/// - **Its word on the tickets.** ``move(_:to:dueDate:decision:)`` moves its copy of a ticket as
///   ``ReportTicket/State/canMove(to:)`` allows, and sends the update on ``updates()``, which the test or preview hands
///   to the desk's ``ReportDesk/receive(_:)``, as an app hands it what it hears from the operator.
/// - **Appeals** of a decision whose appeal is open are recorded with their number and statement, in order, and move
///   its copy of the ticket to ``ReportTicket/State/appealed``, to decide again; any other is
///   ``ModerationError/refused``.
/// - **Scripted errors.** ``setError(_:for:)`` makes every call of a kind fail, before it does anything, until it's
///   cleared: a refusal, a duplicate, a rate limit or an outage, as a test needs.
///
/// As a stand-in for tests and previews it never logs.
public actor InMemoryReportService: ReportService {
    /// A kind of call it answers.
    public enum Call: Sendable, Hashable, CaseIterable {
        /// ``InMemoryReportService/catalogue()``.
        case catalogue
        /// ``InMemoryReportService/file(_:)``.
        case file
        /// ``InMemoryReportService/appeal(_:statement:)``.
        case appeal
    }

    /// An appeal it was given.
    public struct Appeal: Sendable, Hashable {
        /// The number of the ticket appealed.
        public let number: ReportTicket.Number
        /// The person's statement, in their own words.
        public let statement: String

        /// Creates an appeal.
        ///
        /// - Parameters:
        ///   - number: The number of the ticket appealed.
        ///   - statement: The person's statement.
        public init(number: ReportTicket.Number, statement: String) {
            self.number = number
            self.statement = statement
        }
    }

    /// The reports it keeps, each once, in the order they first came.
    public private(set) var reports: [Report] = []
    /// The appeals it took, in order.
    public private(set) var appeals: [Appeal] = []

    private let storedCatalogue: ReportCatalogue
    private let now: @Sendable () -> Date
    private var answers: [Report.ID: ReportTicket.Update] = [:]
    /// Its copy of each ticket, by number, as its answers and moves leave it.
    private var tickets: [ReportTicket.Number: ReportTicket] = [:]
    private var errors: [Call: ModerationError] = [:]
    private var callCounts: [Call: Int] = [:]
    private var readers: [UInt64: AsyncStream<ReportTicket.Update>.Continuation] = [:]
    private var lastReaderID: UInt64 = 0

    /// Creates a service.
    ///
    /// - Parameters:
    ///   - catalogue: The catalogue it publishes, whose reasons it takes reports for.
    ///   - now: The clock that dates its answers.
    public init(catalogue: ReportCatalogue, now: @escaping @Sendable () -> Date = { Date() }) {
        storedCatalogue = catalogue
        self.now = now
    }

    deinit {
        for continuation in readers.values {
            continuation.finish()
        }
    }

    // MARK: Scripting

    /// Makes every call of `kind` fail with `error` from now on, before it does anything, or work again when `error`
    /// is nil.
    public func setError(_ error: ModerationError?, for kind: Call) {
        errors[kind] = error
    }

    /// How many calls of `kind` it was asked, failed ones too.
    public func callCount(of kind: Call) -> Int {
        callCounts[kind, default: 0]
    }

    /// Moves its copy of the ticket `number` to `state`, as the operator does when it acknowledges, decides or closes
    /// a report, and sends the update on ``updates()``: dated by its clock, with its digest of the report as recorded.
    ///
    /// - Parameters:
    ///   - number: The ticket's number.
    ///   - state: Where the ticket is now.
    ///   - dueDate: When it promises to decide by; nil by default.
    ///   - decision: What it decided; nil by default.
    /// - Returns: The update it sent.
    /// - Throws: ``ModerationError/refused`` for a ticket it doesn't hold, or a move
    ///   ``ReportTicket/State/canMove(to:)`` refuses; nothing is sent.
    @discardableResult
    public func move(
        _ number: ReportTicket.Number,
        to state: ReportTicket.State,
        dueDate: Date? = nil,
        decision: ModerationDecision? = nil
    ) throws(ModerationError) -> ReportTicket.Update {
        guard let ticket = tickets[number] else { throw .refused }
        let update = ReportTicket.Update(
            number: number,
            state: state,
            date: now(),
            dueDate: dueDate,
            decision: decision,
            recordDigest: ticket.recordDigest
        )
        guard let moved = ticket.applying(update) else { throw .refused }
        tickets[number] = moved
        for continuation in readers.values {
            continuation.yield(update)
        }
        return update
    }

    /// A stream of the updates ``move(_:to:dueDate:decision:)`` sends from now on, in order, until the reader stops.
    /// Each call makes a stream of its own.
    public func updates() -> AsyncStream<ReportTicket.Update> {
        let (stream, continuation) = AsyncStream.makeStream(of: ReportTicket.Update.self)
        lastReaderID &+= 1
        let id = lastReaderID
        readers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.removeReader(id) }
        }
        return stream
    }

    // MARK: ReportService

    /// The catalogue it was given, unless a scripted error fails the call.
    public func catalogue() throws(ModerationError) -> ReportCatalogue {
        try begin(.catalogue)
        return storedCatalogue
    }

    /// Keeps `report` and answers with its number as sent, or gives the answer it gave before for the same
    /// identifier.
    public func file(_ report: Report) throws(ModerationError) -> ReportTicket.Update {
        try begin(.file)
        if let answer = answers[report.id] {
            return answer
        }
        guard storedCatalogue.lists(report.reasonID, for: report.subject.kind) else { throw .unknownReason }
        let date = now()
        let ticket = ReportTicket(
            id: report.id,
            subject: report.subject,
            reasonID: report.reasonID,
            state: .sent,
            filedDate: date,
            recordDigest: report.recordDigest
        )
        let answer = ReportTicket.Update(
            number: ticket.number,
            state: .sent,
            date: date,
            recordDigest: ticket.recordDigest
        )
        answers[report.id] = answer
        tickets[ticket.number] = ticket
        reports.append(report)
        return answer
    }

    /// Records the appeal of a decision whose appeal is open now, and moves its copy of the ticket to
    /// ``ReportTicket/State/appealed``, its decision's appeal pending, to decide again.
    ///
    /// - Throws: ``ModerationError/refused`` for a ticket it doesn't hold, one not decided, or one whose decision's
    ///   appeal isn't open now; or the error scripted for appeals.
    public func appeal(_ number: ReportTicket.Number, statement: String) throws(ModerationError) {
        try begin(.appeal)
        guard var ticket = tickets[number], ticket.state.canMove(to: .appealed),
              ticket.decision?.appeal?.isOpen(at: now()) == true
        else { throw .refused }
        ticket.state = .appealed
        ticket.decision?.appeal?.state = .pending
        tickets[number] = ticket
        appeals.append(Appeal(number: number, statement: statement))
    }

    /// Counts a call of `kind`, and throws the error scripted for it.
    private func begin(_ kind: Call) throws(ModerationError) {
        callCounts[kind, default: 0] += 1
        if let error = errors[kind] {
            throw error
        }
    }

    private func removeReader(_ id: UInt64) {
        readers[id] = nil
    }
}
