import Foundation

/// An operator's report desk that lives in memory, for tests and previews: it answers as an operator would, records
/// what it was given, and fails a kind of call as a test scripts it.
///
/// ```swift
/// let service = InMemoryReportService(catalogue: catalogue, now: { clock.date })
/// await service.setError(.rateLimited(retryAfter: .seconds(30)), for: .file)
/// ```
///
/// It behaves like this:
///
/// - **Reports, once each.** A report for a reason the catalogue lists for its subject's kind is kept, and answered
///   with its number as ``ReportTicket/State/sent``, dated by its clock, with the report's digest as recorded. A report
///   filed again by its identifier gets the same answer and is kept once. One for a reason the catalogue doesn't list
///   for its kind is ``ModerationError/unknownReason``.
/// - **Appeals** are recorded with their number and statement, in order.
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
    private var errors: [Call: ModerationError] = [:]
    private var callCounts: [Call: Int] = [:]

    /// Creates a service.
    ///
    /// - Parameters:
    ///   - catalogue: The catalogue it publishes, whose reasons it takes reports for.
    ///   - now: The clock that dates its answers.
    public init(catalogue: ReportCatalogue, now: @escaping @Sendable () -> Date = { Date() }) {
        storedCatalogue = catalogue
        self.now = now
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
        guard storedCatalogue.reasons.contains(where: {
            $0.id == report.reasonID && $0.subjects.contains(report.subject.kind)
        }) else { throw .unknownReason }
        let answer = ReportTicket.Update(
            number: ReportTicket.Number(report.id),
            state: .sent,
            date: now(),
            recordDigest: report.recordDigest
        )
        answers[report.id] = answer
        reports.append(report)
        return answer
    }

    /// Records the appeal, unless a scripted error fails the call.
    public func appeal(_ number: ReportTicket.Number, statement: String) throws(ModerationError) {
        try begin(.appeal)
        appeals.append(Appeal(number: number, statement: statement))
    }

    /// Counts a call of `kind`, and throws the error scripted for it.
    private func begin(_ kind: Call) throws(ModerationError) {
        callCounts[kind, default: 0] += 1
        if let error = errors[kind] {
            throw error
        }
    }
}
