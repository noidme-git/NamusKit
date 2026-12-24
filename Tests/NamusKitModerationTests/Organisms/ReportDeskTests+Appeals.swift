import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

// Appeals: only of a decision whose appeal is open, one at a time, through the operator.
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

    @Test("A second appeal while the first is on its way is refused as a duplicate, and the first goes on")
    func appealOnItsWay() async throws {
        let report = try DeskSamples.report()
        let fixture = try await decided(report)
        let number = ReportTicket.Number(report.id)
        await fixture.service.hold(.appeal)
        let first = Task { try await fixture.desk.appeal(number, statement: "Please look again") }
        #expect(await eventually { await fixture.service.callCount(of: .appeal) == 1 })

        await #expect(throws: ModerationError.duplicate) {
            try await fixture.desk.appeal(number, statement: "Please look again")
        }
        await fixture.service.release(.appeal)
        try await first.value
        #expect(await fixture.ticket(report.id)?.state == .appealed)
        #expect(await fixture.service.appeals.count == 1)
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
