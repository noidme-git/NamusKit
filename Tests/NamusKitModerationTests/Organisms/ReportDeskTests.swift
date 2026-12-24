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
