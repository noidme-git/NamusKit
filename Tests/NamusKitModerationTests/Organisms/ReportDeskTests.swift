import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// Filing a report: checked against the catalogue and the desk's limits, made a ticket with its number at once, and
/// sent through the desk's outbox; a repeat gets the ticket filed before.
@Suite(.timeLimit(.minutes(1)))
struct ReportDeskTests {
    @Test("The limits are 200 open tickets, 20 reports an hour, a day for a repeat and 90 days for a closed ticket")
    func defaultLimits() {
        let limits = ReportDesk.Limits()
        #expect(limits.maximumOpenTickets == 200)
        #expect(limits.maximumReportsPerHour == 20)
        #expect(limits.sameReportWindow == .seconds(86_400))
        #expect(limits.keepClosedTickets == .seconds(90 * 86_400))
        #expect(limits.report == Report.Limits())
    }

    @Test("A queued report has its ticket and number at once, waiting, before it's sent")
    func numberBeforeSending() async throws {
        let fixture = try DeskFixture()
        await fixture.service.setError(.unavailable, for: .file)
        try await fixture.desk.start()
        let report = try DeskSamples.report()

        let ticket = try await fixture.desk.file(report)
        #expect(ticket.id == report.id)
        #expect(ticket.number == ReportTicket.Number(report.id))
        #expect(ticket.state == .waiting)
        #expect(ticket.subject == report.subject)
        #expect(ticket.reasonID == report.reasonID)
        #expect(ticket.filedDate == fixture.clock.date)
        #expect(ticket.recordDigest == report.recordDigest)
        #expect(await fixture.desk.tickets() == [ticket])

        // The operator can't be reached: the report waits for the outbox's backoff, its ticket unchanged.
        #expect(await eventually { fixture.clock.pendingWaits.contains { $0 <= .seconds(1) } })
        #expect(await fixture.service.callCount(of: .file) == 1)
        #expect(await fixture.desk.tickets() == [ticket])
        #expect(await fixture.service.reports.isEmpty)
    }

    @Test("A report on the same subject for the same reason within a day gets the ticket filed before")
    func repeatWithinTheWindow() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let first = try await fixture.fileAndSend(DeskSamples.report(id: "report-1"))

        fixture.clock.advance(by: .seconds(86_399))
        #expect(try await fixture.desk.file(DeskSamples.report(id: "report-2")) == first)
        #expect(try await fixture.desk.file(DeskSamples.report(id: "report-1")) == first)
        #expect(await fixture.desk.tickets() == [first])

        // Another reason, or another subject, is another report.
        let urgent = try await fixture.desk.file(DeskSamples.report(id: "report-3", for: "urgent"))
        let other = try await fixture.desk.file(DeskSamples.report(id: "report-4", on: DeskSamples.item("item-2")))
        #expect(urgent.id.rawValue == "report-3")
        #expect(other.id.rawValue == "report-4")

        // A day after the first, the same subject and reason make a new ticket.
        fixture.clock.advance(by: .seconds(1))
        let later = try await fixture.desk.file(DeskSamples.report(id: "report-5"))
        #expect(later.id.rawValue == "report-5")
        #expect(await fixture.desk.tickets().count == 4)
    }

    @Test("A report that failed doesn't stand for a repeat: filing again makes a new ticket")
    func failedIsNoRepeat() async throws {
        let fixture = try DeskFixture()
        await fixture.service.setError(.refused, for: .file)
        try await fixture.desk.start()
        _ = try await fixture.desk.file(DeskSamples.report(id: "report-1"))
        #expect(await fixture.waitFor(.failed, of: try #require(Report.ID(rawValue: "report-1"))))

        await fixture.service.setError(nil, for: .file)
        let again = try await fixture.desk.file(DeskSamples.report(id: "report-2"))
        #expect(again.id.rawValue == "report-2")
        #expect(await fixture.waitFor(.sent, of: again.id))
    }

    @Test("Twenty reports an hour, then a rate limit until the oldest of them is an hour old")
    func hourlyLimit() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        _ = try await fixture.desk.file(DeskSamples.report(on: DeskSamples.item("item-0")))
        fixture.clock.advance(by: .seconds(600))
        for index in 1..<20 {
            _ = try await fixture.desk.file(DeskSamples.report(on: DeskSamples.item("item-\(index)")))
        }

        let next = try DeskSamples.report(on: DeskSamples.item("item-20"))
        await #expect(throws: ModerationError.rateLimited(retryAfter: .seconds(3_000))) {
            try await fixture.desk.file(next)
        }
        fixture.clock.advance(by: .seconds(3_000))
        #expect(try await fixture.desk.file(next).id == next.id)
        await #expect(throws: ModerationError.rateLimited(retryAfter: .seconds(600))) {
            try await fixture.desk.file(DeskSamples.report(on: DeskSamples.item("item-21")))
        }
        #expect(await fixture.desk.tickets().count == 21)
    }

    @Test("At its most open tickets the desk refuses another as a full list; a failed one isn't open")
    func openTicketsLimit() async throws {
        let fixture = try DeskFixture(limits: ReportDesk.Limits(maximumOpenTickets: 2))
        await fixture.service.setError(.refused, for: .file)
        try await fixture.desk.start()
        let refused = try await fixture.desk.file(DeskSamples.report(on: DeskSamples.item("item-0")))
        #expect(await fixture.waitFor(.failed, of: refused.id))

        await fixture.service.setError(nil, for: .file)
        _ = try await fixture.desk.file(DeskSamples.report(on: DeskSamples.item("item-1")))
        _ = try await fixture.desk.file(DeskSamples.report(on: DeskSamples.item("item-2")))
        await #expect(throws: ModerationError.listFull) {
            try await fixture.desk.file(DeskSamples.report(on: DeskSamples.item("item-3")))
        }
        #expect(await fixture.desk.tickets().count == 3)
    }

    @Test(
        "A reason the catalogue doesn't list for the subject's kind is refused as unknown, and nothing is filed",
        arguments: [("fake", "message"), ("missing", "item")]
    )
    func unknownReasons(reason: String, kind: String) async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let subject = kind == "message" ? try DeskSamples.message() : try DeskSamples.item()
        await #expect(throws: ModerationError.unknownReason) {
            try await fixture.desk.file(DeskSamples.report(on: subject, for: reason))
        }
        #expect(await fixture.desk.tickets().isEmpty)
    }

    @Test("A report past the desk's limits for a report is refused as invalid, and nothing is filed")
    func invalidReport() async throws {
        let fixture = try DeskFixture(limits: ReportDesk.Limits(report: Report.Limits(maximumDetailsLength: 10)))
        try await fixture.desk.start()
        await #expect(throws: ModerationError.invalidReport) {
            try await fixture.desk.file(DeskSamples.report(details: "Eleven char"))
        }
        #expect(await fixture.desk.tickets().isEmpty)
    }

    @Test("Before it has started, the desk can't keep a ticket, so it files nothing")
    func notStarted() async throws {
        let fixture = try DeskFixture()
        await #expect(throws: ModerationError.storeFailed) { try await fixture.desk.file(DeskSamples.report()) }
        #expect(await fixture.desk.tickets().isEmpty)
    }
}

// MARK: - The operator's word

extension ReportDeskTests {
    /// The operator's update moving the ticket of `report` to `state`, dated `seconds` after the clock's start.
    static func update(
        _ report: Report,
        _ state: ReportTicket.State,
        at seconds: TimeInterval,
        clock: ManualClock,
        dueDate: Date? = nil,
        decision: ModerationDecision? = nil,
        digest: String? = nil
    ) -> ReportTicket.Update {
        ReportTicket.Update(
            number: ReportTicket.Number(report.id),
            state: state,
            date: clock.startDate.addingTimeInterval(seconds),
            dueDate: dueDate,
            decision: decision,
            recordDigest: digest
        )
    }

    /// A decision to remove the subject, open to appeal until `deadline`.
    static func removal(at date: Date, appealUntil deadline: Date?) -> ModerationDecision {
        ModerationDecision(
            outcome: .removed,
            reasons: [ModerationDecision.Reason(id: "spam", title: "Spam")],
            decisionDate: date,
            appeal: ModerationDecision.Appeal(deadlineDate: deadline, state: .open)
        )
    }

    @Test("A report the operator takes is sent, its digest matched; one it refuses fails")
    func acceptedAndRefused() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let taken = try DeskSamples.report(id: "report-1")
        let sent = try await fixture.fileAndSend(taken)
        #expect(sent.state == .sent)
        #expect(await fixture.desk.recordMatches(sent.number) == true)
        #expect(await fixture.service.reports == [taken])

        await fixture.service.setError(.duplicate, for: .file)
        let copy = try await fixture.desk.file(DeskSamples.report(id: "report-2", for: "urgent"))
        #expect(await fixture.waitFor(.failed, of: copy.id))
        #expect(await fixture.desk.recordMatches(copy.number) == nil)
    }

    @Test("A report the operator asks to wait waits out the time it asks, then is sent")
    func rateLimited() async throws {
        let fixture = try DeskFixture()
        await fixture.service.setError(.rateLimited(retryAfter: .seconds(30)), for: .file)
        try await fixture.desk.start()
        let ticket = try await fixture.desk.file(DeskSamples.report())
        #expect(await eventually { fixture.clock.pendingWaits.contains(.seconds(30)) })
        #expect(await fixture.ticket(ticket.id)?.state == .waiting)

        await fixture.service.setError(nil, for: .file)
        fixture.clock.advance(by: .seconds(30))
        #expect(await fixture.waitFor(.sent, of: ticket.id))
        #expect(await fixture.service.callCount(of: .file) == 2)
    }

    @Test("An update for a ticket the desk doesn't hold changes nothing")
    func unknownNumber() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let sent = try await fixture.fileAndSend(DeskSamples.report(id: "report-1"))
        let stranger = try DeskSamples.report(id: "report-9")
        await fixture.desk.receive(Self.update(stranger, .acknowledged, at: 60, clock: fixture.clock))
        #expect(await fixture.desk.tickets() == [sent])
    }

    @Test("The acknowledgement and the decision keep their dates, the promised due date and the decision")
    func acknowledgedThenDecided() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        _ = try await fixture.fileAndSend(report)
        let start = fixture.clock.startDate
        let due = start.addingTimeInterval(86_400)
        let decision = Self.removal(at: start.addingTimeInterval(3_600), appealUntil: nil)

        await fixture.desk.receive(Self.update(
            report, .acknowledged, at: 60, clock: fixture.clock, dueDate: due, digest: report.recordDigest
        ))
        var ticket = try #require(await fixture.ticket(report.id))
        #expect(ticket.state == .acknowledged)
        #expect(ticket.acknowledgedDate == start.addingTimeInterval(60))
        #expect(ticket.dueDate == due)
        #expect(await fixture.desk.recordMatches(ticket.number) == true)

        await fixture.desk.receive(Self.update(report, .decided, at: 3_600, clock: fixture.clock, decision: decision))
        ticket = try #require(await fixture.ticket(report.id))
        #expect(ticket.state == .decided)
        #expect(ticket.decision == decision)
        #expect(ticket.acknowledgedDate == start.addingTimeInterval(60))
        #expect(ticket.dueDate == due)
    }

    @Test("A decision that comes before its acknowledgement waits for it, and both apply in their dates' order")
    func decisionBeforeAcknowledgement() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        _ = try await fixture.fileAndSend(report)
        let decision = Self.removal(at: fixture.clock.startDate.addingTimeInterval(60), appealUntil: nil)

        await fixture.desk.receive(Self.update(report, .decided, at: 60, clock: fixture.clock, decision: decision))
        #expect(await fixture.ticket(report.id)?.state == .sent)
        await fixture.desk.receive(Self.update(report, .acknowledged, at: 60, clock: fixture.clock))
        let ticket = try #require(await fixture.ticket(report.id))
        #expect(ticket.state == .decided)
        #expect(ticket.decision == decision)
        #expect(ticket.acknowledgedDate == fixture.clock.startDate.addingTimeInterval(60))
    }

    @Test("An update dated as the last applied that comes before its turn waits for it, as quick moves share a second")
    func sameDatedUpdateWaits() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        // Taken by the operator at the clock's start, which dates its answer so.
        _ = try await fixture.fileAndSend(report)
        let decision = Self.removal(at: fixture.clock.startDate, appealUntil: nil)

        await fixture.desk.receive(Self.update(report, .decided, at: 0, clock: fixture.clock, decision: decision))
        await fixture.desk.receive(Self.update(report, .acknowledged, at: 0, clock: fixture.clock))
        let ticket = try #require(await fixture.ticket(report.id))
        #expect(ticket.state == .decided)
        #expect(ticket.decision == decision)
    }

    @Test("A copy of an update, or one older than the last applied, changes nothing")
    func copiesAndOlderUpdates() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        _ = try await fixture.fileAndSend(report)
        let clock = fixture.clock
        let decision = Self.removal(at: clock.startDate.addingTimeInterval(120), appealUntil: nil)
        await fixture.desk.receive(Self.update(report, .acknowledged, at: 60, clock: clock))
        await fixture.desk.receive(Self.update(report, .decided, at: 120, clock: clock, decision: decision))
        let decided = try #require(await fixture.ticket(report.id))

        await fixture.desk.receive(Self.update(report, .acknowledged, at: 60, clock: clock))
        await fixture.desk.receive(Self.update(report, .decided, at: 120, clock: clock, decision: decision))
        await fixture.desk.receive(Self.update(report, .appealed, at: 90, clock: clock))
        #expect(await fixture.ticket(report.id) == decided)
    }

    @Test("A digest that isn't the report's as filed is recorded as no match")
    func digestMismatch() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        let ticket = try await fixture.fileAndSend(report)
        let other = String(repeating: "0", count: 64)
        await fixture.desk.receive(Self.update(report, .acknowledged, at: 60, clock: fixture.clock, digest: other))
        #expect(await fixture.desk.recordMatches(ticket.number) == false)
        #expect(await fixture.ticket(report.id)?.state == .acknowledged)
    }

    @Test("Each change of a ticket comes through the desk's updates, in order")
    func updatesStream() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        let stream = await fixture.desk.updates()
        _ = try await fixture.fileAndSend(report)
        await fixture.desk.receive(Self.update(report, .acknowledged, at: 60, clock: fixture.clock))

        var states: [ReportTicket.State] = []
        for await ticket in stream where ticket.id == report.id {
            states.append(ticket.state)
            if states.count == 3 { break }
        }
        #expect(states == [.waiting, .sent, .acknowledged])
    }
}

// MARK: - Appeals

extension ReportDeskTests {
    /// A desk holding a ticket for `report` the operator decided, whose appeal is open for a week from the decision.
    func decided(_ report: Report) async throws -> DeskFixture {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let number = try await fixture.fileAndSend(report).number
        let clock = fixture.clock
        let decision = Self.removal(at: clock.date, appealUntil: clock.date.addingTimeInterval(7 * 86_400))
        try await fixture.operatorMoves(number, to: .acknowledged)
        try await fixture.operatorMoves(number, to: .decided, decision: decision)
        #expect(await fixture.ticket(report.id)?.state == .decided)
        return fixture
    }

    @Test("An appeal while the decision's appeal is open goes to the operator, and the ticket is appealed")
    func appealWhileOpen() async throws {
        let report = try DeskSamples.report()
        let fixture = try await decided(report)
        let number = ReportTicket.Number(report.id)
        let statement = "It was a joke between friends"
        try await fixture.desk.appeal(number, statement: statement)
        #expect(await fixture.service.appeals == [InMemoryReportService.Appeal(number: number, statement: statement)])
        let ticket = try #require(await fixture.ticket(report.id))
        #expect(ticket.state == .appealed)
        #expect(ticket.decision?.appeal?.state == .pending)

        fixture.clock.advance(by: .seconds(86_400))
        let upheld = Self.removal(at: fixture.clock.date, appealUntil: nil)
        try await fixture.operatorMoves(number, to: .decided, decision: upheld)
        #expect(await fixture.ticket(report.id)?.decision == upheld)
    }

    @Test("An appeal after the decision's deadline is refused, and nothing is sent")
    func appealAfterTheDeadline() async throws {
        let report = try DeskSamples.report()
        let fixture = try await decided(report)
        fixture.clock.advance(by: .seconds(7 * 86_400))
        await #expect(throws: ModerationError.refused) {
            try await fixture.desk.appeal(ReportTicket.Number(report.id), statement: "Too late")
        }
        #expect(await fixture.service.callCount(of: .appeal) == 0)
        #expect(await fixture.ticket(report.id)?.state == .decided)
    }

    @Test("An appeal of a ticket not decided, or not held, is refused, and nothing is sent")
    func appealNotDecided() async throws {
        let fixture = try DeskFixture()
        try await fixture.desk.start()
        let report = try DeskSamples.report()
        let ticket = try await fixture.fileAndSend(report)
        await #expect(throws: ModerationError.refused) {
            try await fixture.desk.appeal(ticket.number, statement: "Please look again")
        }
        let stranger = ReportTicket.Number(try DeskSamples.report(id: "report-9").id)
        await #expect(throws: ModerationError.refused) {
            try await fixture.desk.appeal(stranger, statement: "Please look again")
        }
        #expect(await fixture.service.callCount(of: .appeal) == 0)
    }

    @Test("An appeal the operator can't take now leaves the ticket decided, to appeal again")
    func appealUnavailable() async throws {
        let report = try DeskSamples.report()
        let fixture = try await decided(report)
        await fixture.service.setError(.unavailable, for: .appeal)
        await #expect(throws: ModerationError.unavailable) {
            try await fixture.desk.appeal(ReportTicket.Number(report.id), statement: "Please look again")
        }
        #expect(await fixture.ticket(report.id)?.state == .decided)
        #expect(await fixture.ticket(report.id)?.decision?.appeal?.state == .open)
    }
}
