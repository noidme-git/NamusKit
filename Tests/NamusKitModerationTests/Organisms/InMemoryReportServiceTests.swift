import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// The in-memory operator meets the report service's seam: it lists its catalogue, takes each report once by its
/// identifier, records appeals, and fails a kind of call as a test scripts it.
@Suite(.timeLimit(.minutes(1)))
struct InMemoryReportServiceTests {
    let clock = ManualClock()

    func makeService() throws -> InMemoryReportService {
        let clock = clock
        return InMemoryReportService(catalogue: try DeskSamples.catalogue(), now: { clock.date })
    }

    /// Files `report` through any service, as a desk does: only the seam is known here.
    func file(
        _ report: Report,
        through service: some ReportService
    ) async throws(ModerationError) -> ReportTicket.Update {
        try await service.file(report)
    }

    @Test("Filing gives the report's number as sent, dated by its clock, with the digest of the report it recorded")
    func filing() async throws {
        let service = try makeService()
        let report = try DeskSamples.report()
        let answer = try await file(report, through: service)
        #expect(answer.number == ReportTicket.Number(report.id))
        #expect(answer.state == .sent)
        #expect(answer.date == clock.date)
        #expect(answer.recordDigest == report.recordDigest)
        #expect(await service.reports == [report])
    }

    @Test("A report filed again by its identifier gives the same answer and is held once")
    func idempotentByIdentifier() async throws {
        let service = try makeService()
        let report = try DeskSamples.report()
        let first = try await file(report, through: service)
        clock.advance(by: .seconds(60))
        #expect(try await file(report, through: service) == first)
        #expect(await service.reports == [report])
        #expect(await service.callCount(of: .file) == 2)
    }

    @Test("A report for a reason the catalogue doesn't list for its subject's kind is refused as an unknown reason")
    func unknownReason() async throws {
        let service = try makeService()
        let report = try DeskSamples.report(on: DeskSamples.message(), for: "fake")
        await #expect(throws: ModerationError.unknownReason) { try await file(report, through: service) }
        #expect(await service.reports.isEmpty)
    }

    @Test(
        "A scripted error fails each call of its kind and keeps nothing, until it's cleared",
        arguments: [ModerationError.refused, .duplicate, .rateLimited(retryAfter: .seconds(30)), .unavailable]
    )
    func scriptedErrors(_ error: ModerationError) async throws {
        let service = try makeService()
        let report = try DeskSamples.report()
        await service.setError(error, for: .file)
        await #expect(throws: error) { try await file(report, through: service) }
        #expect(await service.reports.isEmpty)

        await service.setError(nil, for: .file)
        #expect(try await file(report, through: service).state == .sent)
        #expect(await service.reports == [report])
    }

    @Test("A held call waits until it's released, and one cancelled while it waits fails as unavailable")
    func heldCalls() async throws {
        let service = try makeService()
        let report = try DeskSamples.report()
        await service.hold(.file)
        let held = Task { try await file(report, through: service) }
        let cancelled = Task { try await file(DeskSamples.report(id: "report-2"), through: service) }
        #expect(await eventually { await service.callCount(of: .file) == 2 })
        #expect(await service.reports.isEmpty)

        cancelled.cancel()
        await #expect(throws: ModerationError.unavailable) { try await cancelled.value }
        await service.release(.file)
        #expect(try await held.value.state == .sent)
        #expect(await service.reports == [report])
    }

    @Test("Its catalogue is the one it was given, and it fails as scripted")
    func catalogue() async throws {
        let service = try makeService()
        #expect(try await service.catalogue() == DeskSamples.catalogue())
        await service.setError(.unavailable, for: .catalogue)
        await #expect(throws: ModerationError.unavailable) { try await service.catalogue() }
    }

    @Test("An appeal of a decision open to appeal is recorded with its number and statement, and fails as scripted")
    func appeals() async throws {
        let service = try makeService()
        let report = try DeskSamples.report(id: "report-1")
        let number = try await decided(report, by: service, appealFor: .seconds(86_400))
        let statement = "It was a joke between friends"
        try await service.appeal(number, statement: statement)
        #expect(await service.appeals == [InMemoryReportService.Appeal(number: number, statement: statement)])

        await service.setError(.refused, for: .appeal)
        await #expect(throws: ModerationError.refused) { try await service.appeal(number, statement: "Again") }
        #expect(await service.appeals.count == 1)
    }
}

// MARK: - The operator's word

extension InMemoryReportServiceTests {
    /// Files `report` with `service` and moves its ticket on to decided, open to appeal for `window` when one is given.
    func decided(
        _ report: Report,
        by service: InMemoryReportService,
        appealFor window: Duration?
    ) async throws -> ReportTicket.Number {
        let number = try await file(report, through: service).number
        try await service.move(number, to: .acknowledged)
        let appeal = window.map { ModerationDecision.Appeal(deadlineDate: clock.date + $0.timeInterval, state: .open) }
        try await service.move(number, to: .decided, decision: ModerationDecision(
            outcome: .removed,
            reasons: [ModerationDecision.Reason(id: "spam", title: "Spam")],
            decisionDate: clock.date,
            appeal: appeal
        ))
        return number
    }

    /// The updates the service sends, once `count` of them have come.
    func updates(_ stream: AsyncStream<ReportTicket.Update>, count: Int) async -> [ReportTicket.Update] {
        var updates: [ReportTicket.Update] = []
        for await update in stream {
            updates.append(update)
            if updates.count == count { break }
        }
        return updates
    }

    @Test("Its moves of a ticket come on its updates, dated by its clock, with its digest of the report as recorded")
    func scriptedUpdates() async throws {
        let service = try makeService()
        let report = try DeskSamples.report()
        let number = try await file(report, through: service).number
        let stream = await service.updates()
        let due = clock.date.addingTimeInterval(86_400)
        let decision = ModerationDecision(outcome: .dismissed, reasons: [], decisionDate: clock.date)

        clock.advance(by: .seconds(60))
        let acknowledged = try await service.move(number, to: .acknowledged, dueDate: due)
        clock.advance(by: .seconds(60))
        let decided = try await service.move(number, to: .decided, decision: decision)

        #expect(acknowledged == ReportTicket.Update(
            number: number,
            state: .acknowledged,
            date: clock.startDate.addingTimeInterval(60),
            dueDate: due,
            recordDigest: report.recordDigest
        ))
        #expect(decided == ReportTicket.Update(
            number: number,
            state: .decided,
            date: clock.startDate.addingTimeInterval(120),
            decision: decision,
            recordDigest: report.recordDigest
        ))
        #expect(await updates(stream, count: 2) == [acknowledged, decided])
    }

    @Test("A move the states refuse, or of a ticket it doesn't hold, is refused, and sends nothing")
    func refusedMoves() async throws {
        let service = try makeService()
        let number = try await file(DeskSamples.report(id: "report-1"), through: service).number
        let stranger = ReportTicket.Number(try DeskSamples.report(id: "report-9").id)
        let stream = await service.updates()

        await #expect(throws: ModerationError.refused) { try await service.move(number, to: .decided) }
        await #expect(throws: ModerationError.refused) { try await service.move(number, to: .sent) }
        await #expect(throws: ModerationError.refused) { try await service.move(stranger, to: .acknowledged) }
        let acknowledged = try await service.move(number, to: .acknowledged)
        #expect(await updates(stream, count: 1) == [acknowledged])
    }

    @Test("An appeal moves the decision back for the operator to decide again; one it can't take is refused")
    func appealsAsTheOperatorTakesThem() async throws {
        let service = try makeService()
        let open = try await decided(DeskSamples.report(id: "report-1"), by: service, appealFor: .seconds(3_600))
        let final = try await decided(DeskSamples.report(id: "report-2"), by: service, appealFor: nil)
        let undecided = try await file(DeskSamples.report(id: "report-3", for: "urgent"), through: service).number
        let stranger = ReportTicket.Number(try DeskSamples.report(id: "report-9").id)

        try await service.appeal(open, statement: "Please look again")
        let upheld = ModerationDecision(outcome: .removed, reasons: [], decisionDate: clock.date)
        #expect(try await service.move(open, to: .decided, decision: upheld).state == .decided)

        for number in [final, undecided, stranger] {
            await #expect(throws: ModerationError.refused) { try await service.appeal(number, statement: "Again") }
        }
        let late = try await decided(DeskSamples.report(id: "report-4"), by: service, appealFor: .seconds(3_600))
        clock.advance(by: .seconds(3_600))
        await #expect(throws: ModerationError.refused) { try await service.appeal(late, statement: "Too late") }
        #expect(await service.appeals.map(\.number) == [open])
    }
}

// MARK: - Through the desk

extension InMemoryReportServiceTests {
    static let finalAnswers: [(error: ModerationError?, state: ReportTicket.State)] = [
        (nil, .sent), (.refused, .failed), (.duplicate, .failed)
    ]

    @Test("A scripted answer that ends the send reaches the desk through its transport", arguments: finalAnswers)
    func finalAnswerReachesTheDesk(error: ModerationError?, state: ReportTicket.State) async throws {
        let fixture = try DeskFixture(clock: clock)
        await fixture.service.setError(error, for: .file)
        try await fixture.desk.start()
        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await fixture.waitFor(state, of: ticket.id))
        #expect(await fixture.service.callCount(of: .file) == 1)
    }

    static let waitingAnswers: [(error: ModerationError, longestWait: Duration)] = [
        (.rateLimited(retryAfter: .seconds(30)), .seconds(30)), (.unavailable, .seconds(1))
    ]

    @Test(
        "A scripted answer that asks the report to wait reaches the desk through its transport: it waits, then goes",
        arguments: waitingAnswers
    )
    func waitingAnswerReachesTheDesk(error: ModerationError, longestWait: Duration) async throws {
        let fixture = try DeskFixture(clock: clock)
        await fixture.service.setError(error, for: .file)
        try await fixture.desk.start()
        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await eventually { fixture.clock.pendingWaits.contains { $0 > .zero && $0 <= longestWait } })
        #expect(await fixture.ticket(ticket.id)?.state == .waiting)

        await fixture.service.setError(nil, for: .file)
        fixture.clock.advance(by: longestWait)
        #expect(await fixture.waitFor(.sent, of: ticket.id))
        #expect(await fixture.service.callCount(of: .file) == 2)
    }

    @Test("Its updates, handed to the desk, move the desk's ticket as they move its own")
    func updatesReachTheDesk() async throws {
        let fixture = try DeskFixture(clock: clock)
        try await fixture.desk.start()
        let service = fixture.service
        let desk = fixture.desk
        let updates = await service.updates()
        let handing = Task {
            for await update in updates {
                await desk.receive(update)
            }
        }
        defer { handing.cancel() }
        let report = try DeskSamples.report()
        _ = try await fixture.fileAndSend(report)

        let number = try await decided(report, by: service, appealFor: .seconds(3_600))
        #expect(await fixture.waitFor(.decided, of: report.id))
        #expect(await desk.recordMatches(number) == true)
        try await desk.appeal(number, statement: "Please look again")
        #expect(await fixture.ticket(report.id)?.state == .appealed)

        let upheld = ModerationDecision(outcome: .removed, reasons: [], decisionDate: clock.date)
        try await service.move(number, to: .decided, decision: upheld)
        #expect(await eventually { await fixture.ticket(report.id)?.decision == upheld })
        #expect(await fixture.ticket(report.id)?.state == .decided)
    }
}
