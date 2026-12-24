import Foundation
import NamusKitCore
import NamusKitSync

/// Where a person's reports live on the device: each report they file becomes a ticket with its number at once, goes
/// to the operator through an outbox of the desk's own, and follows the operator's word on it to a decision, which
/// they may appeal.
///
/// Make one when the app starts, start it once the app can read its files, and file every report through it, whatever
/// a person reports from:
///
/// ```swift
/// let desk = ReportDesk(
///     service: OperatorService(client: client),
///     catalogueSource: { await catalogues.latest() },
///     store: DiskFileStore(
///         directory: .applicationSupportDirectory.appending(path: "Reports"),
///         protection: .completeUntilFirstUserAuthentication,
///         isExcludedFromBackup: true
///     ),
///     log: log
/// )
/// try await desk.start()
///
/// let ticket = try await desk.file(report)   // waiting, with its number
/// for await ticket in await desk.updates() { show(ticket) }
/// ```
///
/// It holds to these rules, whichever ``ReportService`` it's given:
///
/// - **Checked, then sent once.** A report names a reason the catalogue lists for its subject's kind, and stays within
///   the desk's ``Limits``: so many open tickets, so many reports an hour, and its contents within ``Limits/report``.
///   A report on the same subject for the same reason within ``Limits/sameReportWindow`` gets the ticket filed before.
///   One that passes is kept as a ticket in ``ReportTicket/State/waiting``, with its number, and goes through an
///   outbox kept across relaunches, tried again while the operator can't be reached or asks for fewer reports.
/// - **The operator's word.** Once the operator takes a report its ticket is ``ReportTicket/State/sent``, and a report
///   it refuses, or holds already, is ``ReportTicket/State/failed``: filing again makes a new report. What the operator
///   says of a ticket later comes through ``receive(_:)`` from wherever the app gets it, and moves the ticket as
///   ``ReportTicket/State/canMove(to:)`` allows, in the order of the updates' dates.
/// - **Appeals.** ``appeal(_:statement:)`` goes to the operator while the decision's appeal is open.
/// - **Files.** The tickets live in one file under the desk's directory of the store, and the waiting reports in its
///   outbox's, beside it. A ticket closed or failed is kept ``Limits/keepClosedTickets`` after it ended, then goes.
///
/// Its log, under "moderation.desk", holds states, counts and error cases, never a report's words, a subject, a
/// number or an identifier; its outbox writes under "sync", with identifiers redacted.
public actor ReportDesk {
    /// How much the desk takes: how many tickets may be open, how fast reports may come, and how long tickets are kept.
    public struct Limits: Sendable, Hashable {
        /// The most tickets open at once, neither closed nor failed: a report past them is
        /// ``ModerationError/listFull``. 200 by default.
        public var maximumOpenTickets: Int
        /// The most reports filed in any hour: a report past them is ``ModerationError/rateLimited(retryAfter:)``, with
        /// the wait until the oldest of them is an hour old. 20 by default.
        public var maximumReportsPerHour: Int
        /// How long after a report another on the same subject for the same reason gets its ticket rather than a new
        /// one. A day by default.
        public var sameReportWindow: Duration
        /// How long a ticket is kept after it closed or failed. 90 days by default.
        public var keepClosedTickets: Duration
        /// How much a person may put in a report; the kit's ``Report/Limits`` by default.
        public var report: Report.Limits

        /// Creates limits.
        ///
        /// - Parameters:
        ///   - maximumOpenTickets: The most tickets open at once; 200 by default.
        ///   - maximumReportsPerHour: The most reports filed in any hour; 20 by default.
        ///   - sameReportWindow: How long a repeat gets the ticket filed before; a day by default.
        ///   - keepClosedTickets: How long a ticket is kept after it closed or failed; 90 days by default.
        ///   - report: How much a person may put in a report; the kit's limits by default.
        public init(
            maximumOpenTickets: Int = 200,
            maximumReportsPerHour: Int = 20,
            sameReportWindow: Duration = .seconds(86_400),
            keepClosedTickets: Duration = .seconds(90 * 86_400),
            report: Report.Limits = Report.Limits()
        ) {
            self.maximumOpenTickets = maximumOpenTickets
            self.maximumReportsPerHour = maximumReportsPerHour
            self.sameReportWindow = sameReportWindow
            self.keepClosedTickets = keepClosedTickets
            self.report = report
        }
    }

    /// The work the desk runs on its own.
    enum Work: Hashable, Sendable {
        /// Applying what the operator answers the reports sent.
        case answers
        /// Following the outbox's updates, for the reports it gives up on.
        case outboxUpdates
    }

    let service: any ReportService
    let catalogueSource: @Sendable () async -> ReportCatalogue
    let files: TicketFile
    let limits: Limits
    let now: @Sendable () -> Date
    let log: Log
    let outbox: Outbox
    let answers: AsyncStream<ReportTransport.Answer>
    let tasks = OwnedTasks<Work>()

    /// The tickets the desk holds, by their reports' identifiers.
    var records: [Report.ID: Record] = [:]
    /// The catalogue read last; nil until it's first needed.
    var cachedCatalogue: ReportCatalogue?
    /// Whether ``start()`` began, and didn't fail.
    var isStarted = false
    /// Whether the tickets file has been read, so tickets can be kept.
    var isLoaded = false
    /// Whether the tickets file is in a version newer than this kit reads, and so left as it is in this run.
    var isHeldBack = false
    /// Updates that came before the tickets file was read, applied once it is.
    var earlyUpdates: [ReportTicket.Update] = []
    /// How many of the operator's updates the desk has ignored in this run: for tickets it doesn't hold, or moves the
    /// state map refuses.
    var ignoredUpdateCount = 0
    /// The tickets whose appeal is on its way.
    var appealing: Set<Report.ID> = []
    var subscribers: [UInt64: AsyncStream<ReportTicket>.Continuation] = [:]
    var lastSubscriberID: UInt64 = 0

    /// Creates a desk. It reads nothing and sends nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - service: The operator's desk the reports and appeals go to.
    ///   - catalogueSource: Where the operator's catalogue comes from, such as a source that keeps the last good copy
    ///     and falls back to the app's own; asked when the desk first needs it, and on ``catalogue(refresh:)``.
    ///   - store: Where the desk keeps its tickets and the reports on their way, which are the person's data: protect
    ///     its files (on iOS, at least until the first unlock) and keep them out of backups.
    ///   - directory: The directory of `store` the desk keeps its files in; one of its own.
    ///   - limits: How much the desk takes, and how long it keeps tickets.
    ///   - clock: The clock that times the outbox's backoffs and waits.
    ///   - now: The date now, which tickets are dated by and the limits count from.
    ///   - log: Where the desk writes what it does, under "moderation.desk", each send under "moderation.transport",
    ///     and its outbox under "sync".
    public init(
        service: any ReportService,
        catalogueSource: @escaping @Sendable () async -> ReportCatalogue,
        store: some FileStore,
        directory: String = "reports",
        limits: Limits = Limits(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "moderation.desk"
        let (transport, answers) = ReportTransport.make(service: service, log: log)
        self.service = service
        self.catalogueSource = catalogueSource
        files = TicketFile(store: store, directory: directory)
        self.limits = limits
        self.now = now
        self.log = log
        self.answers = answers
        // A refusal is final, as the operator's answer is, and an outage waits, up to the outbox's week.
        outbox = Outbox(
            transports: [transport],
            store: store,
            directory: "\(directory)/outbox",
            policy: Outbox.Policy(maximumAttempts: 1),
            clock: clock,
            now: now,
            log: log
        )
    }

    deinit {
        for continuation in subscribers.values {
            continuation.finish()
        }
    }

    // MARK: Running

    /// Reads the tickets the desk keeps, and starts sending the reports on their way and following what the operator
    /// answers.
    ///
    /// Call it once the app can read its files. Calling it again does nothing.
    ///
    /// - Throws: ``ModerationError/storeFailed`` when the files can't be read now, as before the device's first
    ///   unlock. Nothing starts; call it again later.
    public func start() async throws(ModerationError) {
        guard !isStarted else {
            log.debug("Asked to start while started: nothing to do")
            return
        }
        isStarted = true
        do {
            if !isLoaded {
                try load()
            }
            followAnswers()
            await followOutbox()
            try await outbox.start()
        } catch {
            isStarted = false
            log.error("Couldn't start: the files can't be read now: \(error)")
            throw .storeFailed
        }
        await reconcileTickets()
        applyEarlyUpdates()
        prune()
        log.info("Started with \(records.count) tickets, \(openCount) open")
    }

    // MARK: The catalogue

    /// The operator's catalogue: the one read last, or a fresh one from the catalogue source when `refresh` is true or
    /// none was read yet.
    ///
    /// - Parameter refresh: Whether to ask the catalogue source again; false by default.
    public func catalogue(refresh: Bool = false) async -> ReportCatalogue {
        if !refresh, let cachedCatalogue {
            return cachedCatalogue
        }
        let catalogue = await catalogueSource()
        cachedCatalogue = catalogue
        log.debug("Read the catalogue: \(catalogue.reasons.count) reasons")
        return catalogue
    }

    // MARK: Filing

    /// Files `report`: checks it, keeps its ticket and sends it, and gives back the ticket, waiting to be sent, with
    /// its number. A repeat gets the ticket filed before, as it is now: the same report again, or one on the same
    /// subject for the same reason within ``Limits/sameReportWindow``, unless that one failed.
    ///
    /// - Parameter report: What the person reports.
    /// - Throws: ``ModerationError/unknownReason`` for a reason the catalogue doesn't list for the subject's kind;
    ///   ``ModerationError/invalidReport`` for a report past ``Limits/report``; ``ModerationError/listFull`` at
    ///   ``Limits/maximumOpenTickets``; ``ModerationError/rateLimited(retryAfter:)`` at
    ///   ``Limits/maximumReportsPerHour``; and ``ModerationError/storeFailed`` before the desk has started.
    public func file(_ report: Report) async throws(ModerationError) -> ReportTicket {
        let catalogue = await catalogue()
        guard isLoaded else {
            log.warning("Asked to file a report before the tickets were read: refused")
            throw .storeFailed
        }
        let kind = report.subject.kind.rawValue
        guard catalogue.lists(report.reasonID, for: report.subject.kind) else {
            log.warning("A report on a \(public: kind) named a reason the catalogue doesn't list for it: refused")
            throw .unknownReason
        }
        do {
            _ = try report.validated(limits: limits.report)
        } catch {
            log.warning("A report on a \(public: kind) is past the limits of a report: refused")
            throw error
        }
        prune()
        let date = now()
        if let ticket = repeatTicket(of: report, at: date) {
            log.info("A report on a \(public: kind) repeats one filed before: its ticket stands")
            return ticket
        }
        try checkLimits(at: date)
        let payload: Data
        do {
            payload = try ReportTransport.payload(for: report)
        } catch {
            log.warning("Couldn't write a report on a \(public: kind) to send: refused")
            throw .invalidReport
        }
        let ticket = ReportTicket(
            id: report.id,
            subject: report.subject,
            reasonID: report.reasonID,
            filedDate: date,
            recordDigest: report.recordDigest
        )
        store(Record(ticket: ticket))
        await outbox.add(Outbox.Item(
            id: report.id.rawValue,
            destination: ReportTransport.destination(for: report.id),
            payload: payload
        ))
        log.info("Filed a report on a \(public: kind): \(openCount) open")
        return ticket
    }

    /// The ticket a report repeats: the report's own, or one on its subject for its reason filed within the window
    /// that didn't fail.
    private func repeatTicket(of report: Report, at date: Date) -> ReportTicket? {
        if let record = records[report.id] {
            return record.ticket
        }
        let window = limits.sameReportWindow.timeInterval
        return records.values.map(\.ticket).filter { ticket in
            ticket.subject.id == report.subject.id
                && ticket.reasonID == report.reasonID
                && ticket.state != .failed
                && date.timeIntervalSince(ticket.filedDate) < window
        }.max { $0.filedDate < $1.filedDate }
    }

    /// Throws when another report would pass the open tickets' limit, or the hour's.
    private func checkLimits(at date: Date) throws(ModerationError) {
        guard openCount < limits.maximumOpenTickets else {
            log.warning("A report would pass the most open tickets, \(limits.maximumOpenTickets): refused")
            throw .listFull
        }
        let hour: TimeInterval = 3_600
        let recent = records.values.map(\.ticket.filedDate).filter { date.timeIntervalSince($0) < hour }
        guard recent.count < limits.maximumReportsPerHour else {
            let oldest = recent.min() ?? date
            log.warning("A report would pass the most reports an hour, \(limits.maximumReportsPerHour): it waits")
            throw .rateLimited(retryAfter: .seconds(oldest.timeIntervalSince(date) + hour))
        }
    }

    // MARK: Reading

    /// The tickets the desk holds, the latest filed first.
    public func tickets() -> [ReportTicket] {
        prune()
        return records.values.map(\.ticket).sorted {
            ($0.filedDate, $0.id.rawValue) > ($1.filedDate, $1.id.rawValue)
        }
    }

    /// Whether the operator recorded the report of the ticket `number` as it was filed: the match of the digest the
    /// operator gave last against the ticket's ``ReportTicket/recordDigest``; nil while no update has given one, or for
    /// a ticket the desk doesn't hold.
    ///
    /// - Parameter number: The ticket's number.
    public func recordMatches(_ number: ReportTicket.Number) -> Bool? {
        record(numbered: number)?.recordMatch
    }

    /// A stream of each ticket as it changes from now on, in the order the changes happen, until the reader stops.
    ///
    /// Each call makes a stream of its own, so several screens can follow the desk at once; a ticket that goes after
    /// ``Limits/keepClosedTickets`` leaves ``tickets()`` without an update.
    public func updates() -> AsyncStream<ReportTicket> {
        let (stream, continuation) = AsyncStream.makeStream(of: ReportTicket.self)
        lastSubscriberID &+= 1
        let id = lastSubscriberID
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        log.debug("A reader follows the tickets: \(subscribers.count) in all")
        return stream
    }

    // MARK: Helpers

    /// How many tickets are open: neither closed nor failed.
    var openCount: Int {
        records.values.count { !$0.ticket.state.isEnd }
    }

    /// The record of the ticket numbered `number`, if the desk holds one.
    func record(numbered number: ReportTicket.Number) -> Record? {
        records.values.first { $0.ticket.number == number }
    }

    /// Keeps `record`, dating its end when its ticket has just closed or failed, saves the tickets and hands the ticket
    /// to the readers.
    func store(_ record: Record) {
        var record = record
        if record.ticket.state.isEnd, record.endDate == nil {
            record.endDate = now()
            record.heldUpdates = []
        }
        records[record.ticket.id] = record
        save()
        for continuation in subscribers.values {
            continuation.yield(record.ticket)
        }
    }

    private func unsubscribe(_ id: UInt64) {
        guard subscribers.removeValue(forKey: id) != nil else { return }
        log.debug("A reader stopped following the tickets: \(subscribers.count) left")
    }
}

extension ReportCatalogue {
    /// Whether the catalogue lists the reason `reason` for reporting a `kind` of subject.
    func lists(_ reason: Reason.ID, for kind: ReportSubject.Kind) -> Bool {
        reasons.contains { $0.id == reason && $0.subjects.contains(kind) }
    }
}

extension ReportTicket.State {
    /// Whether a ticket in this state is done with: closed, or failed.
    var isEnd: Bool {
        self == .closed || self == .failed
    }
}
