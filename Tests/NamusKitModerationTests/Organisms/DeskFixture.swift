import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// What the desk's suites file reports with: a catalogue, subjects and reports, all neutral of any app.
enum DeskSamples {
    /// The reasons the sample operator lists: "spam" for anything, "fake" for items only, and the pinned "urgent" on
    /// a clock that promises an acknowledgement within two hours and a decision within a day.
    static func catalogue() throws -> ReportCatalogue {
        let fast = try #require(ResponseClock.ID(rawValue: "fast"))
        return ReportCatalogue(
            version: 1,
            issuedDate: Date(timeIntervalSince1970: 1_700_000_000),
            reasons: [
                ReportCatalogue.Reason(id: try reasonID("spam"), title: "Spam"),
                ReportCatalogue.Reason(id: try reasonID("fake"), title: "Fake", subjects: [.item]),
                ReportCatalogue.Reason(id: try reasonID("urgent"), title: "Urgent", clockID: fast, isPinned: true)
            ],
            clocks: [ResponseClock(id: fast, acknowledgeWithin: .seconds(7_200), resolveWithin: .seconds(86_400))]
        )
    }

    /// The sample catalogue with one more reason, "other", whose reports must say what happened.
    static func catalogueAskingForDetails() throws -> ReportCatalogue {
        var catalogue = try catalogue()
        let other = ReportCatalogue.Reason(id: try reasonID("other"), title: "Other", requiresDetails: true)
        catalogue.reasons.append(other)
        return catalogue
    }

    static func reasonID(_ text: String) throws -> ReportCatalogue.Reason.ID {
        try #require(ReportCatalogue.Reason.ID(rawValue: text))
    }

    /// An item, such as a listing, by its identifier.
    static func item(_ text: String = "item-1") throws -> ReportSubject {
        .item(try #require(ContentID(rawValue: text)), owner: PersonID(rawValue: "owner-1"))
    }

    /// A message in a conversation.
    static func message(_ text: String = "message-1") throws -> ReportSubject {
        .message(
            try #require(ContentID(rawValue: text)),
            in: try #require(ContentID(rawValue: "conversation-1")),
            author: try #require(PersonID(rawValue: "author-1"))
        )
    }

    /// A report on `subject` for `reason`, with the person's words in it.
    static func report(
        id: String? = nil,
        on subject: ReportSubject? = nil,
        for reason: String = "spam",
        details: String = "Asked for money first",
        creationDate: Date = Date(timeIntervalSince1970: 1_767_225_600)
    ) throws -> Report {
        Report(
            id: try id.map { try #require(Report.ID(rawValue: $0)) } ?? Report.ID(),
            subject: try subject ?? item(),
            reasonID: try reasonID(reason),
            details: details,
            creationDate: creationDate
        )
    }
}

/// A desk over the in-memory operator, on a clock the test moves, with its files in a store that fails on demand.
struct DeskFixture {
    let clock: ManualClock
    let files: FaultInjectingFileStore
    let service: InMemoryReportService
    let catalogue: ReportCatalogue
    let limits: ReportDesk.Limits
    let log: Log
    let desk: ReportDesk

    /// Creates a desk, not started, over a new operator unless one is given, with the sample catalogue unless another
    /// is given.
    init(
        limits: ReportDesk.Limits = ReportDesk.Limits(),
        clock: ManualClock = ManualClock(),
        files: FaultInjectingFileStore = FaultInjectingFileStore(),
        service: InMemoryReportService? = nil,
        catalogue: ReportCatalogue? = nil,
        log: Log = .disabled
    ) throws {
        let catalogue = try catalogue ?? DeskSamples.catalogue()
        let service = service ?? InMemoryReportService(catalogue: catalogue, now: { clock.date })
        self.clock = clock
        self.files = files
        self.service = service
        self.catalogue = catalogue
        self.limits = limits
        self.log = log
        desk = ReportDesk(
            service: service,
            catalogueSource: { catalogue },
            store: files,
            limits: limits,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    /// The same files, clock and operator, with a new desk, as after the app is launched again.
    func relaunched() throws -> DeskFixture {
        try DeskFixture(limits: limits, clock: clock, files: files, service: service, catalogue: catalogue, log: log)
    }

    /// The desk's ticket for the report `id`, if it holds one.
    func ticket(_ id: Report.ID) async -> ReportTicket? {
        await desk.tickets().first { $0.id == id }
    }

    /// Waits until the desk's ticket for the report `id` is in `state`.
    func waitFor(_ state: ReportTicket.State, of id: Report.ID) async -> Bool {
        await eventually { await ticket(id)?.state == state }
    }

    /// Has the operator move the ticket `number` to `state`, and hands its update to the desk, as an app hands it
    /// what it hears from the operator.
    @discardableResult
    func operatorMoves(
        _ number: ReportTicket.Number,
        to state: ReportTicket.State,
        dueDate: Date? = nil,
        decision: ModerationDecision? = nil
    ) async throws -> ReportTicket.Update {
        let update = try await service.move(number, to: state, dueDate: dueDate, decision: decision)
        await desk.receive(update)
        return update
    }

    /// Files `report`, and waits until the operator has taken it.
    @discardableResult
    func fileAndSend(_ report: Report) async throws -> ReportTicket {
        _ = try await desk.file(report)
        #expect(await waitFor(.sent, of: report.id))
        return try #require(await ticket(report.id))
    }
}
