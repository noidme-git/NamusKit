import Foundation
import NamusKitCore
import NamusKitCoreTesting
@testable import NamusKitModeration
import NamusKitSync
import Testing

/// The way the desk's outbox carries reports: it reads the report an item holds, files it with the service, and turns
/// the operator's answer into the outbox's outcome, telling the desk what the operator said of a report it took or
/// refused.
@Suite(.timeLimit(.minutes(1)))
struct ReportTransportTests {
    typealias Answer = ReportTransport.Answer

    let clock = ManualClock()

    func makeService() throws -> InMemoryReportService {
        let clock = clock
        return InMemoryReportService(catalogue: try DeskSamples.catalogue(), now: { clock.date })
    }

    func item(for report: Report) throws -> Outbox.Item {
        Outbox.Item(
            id: report.id.rawValue,
            destination: ReportTransport.destination(for: report.id),
            payload: try ReportTransport.payload(for: report)
        )
    }

    /// The answers the transport told, once `count` of them have come.
    func answers(_ stream: AsyncStream<Answer>, count: Int) async -> [Answer] {
        var answers: [Answer] = []
        for await answer in stream {
            answers.append(answer)
            if answers.count == count { break }
        }
        return answers
    }

    // MARK: Outcomes

    static let outcomes: [(error: ModerationError?, outcome: Outbox.SendOutcome)] = [
        (nil, .accepted),
        (.refused, .refused),
        (.duplicate, .refused),
        (.unknownReason, .refused),
        (.invalidReport, .refused),
        (.rateLimited(retryAfter: .seconds(30)), .rateLimited(retryAfter: .seconds(30))),
        (.rateLimited(retryAfter: nil), .rateLimited(retryAfter: nil)),
        (.unavailable, .unavailable),
        (.storeFailed, .unavailable)
    ]

    @Test("Each answer of the operator becomes the outbox's outcome", arguments: outcomes)
    func eachAnswersOutcome(error: ModerationError?, outcome: Outbox.SendOutcome) async throws {
        let service = try makeService()
        await service.setError(error, for: .file)
        let (transport, _) = ReportTransport.make(service: service, log: .disabled)
        #expect(await transport.send(try item(for: DeskSamples.report())) == outcome)
        #expect(await service.callCount(of: .file) == 1)
    }

    @Test("A report taken tells the desk the operator's answer, and a refusal tells it why; a wait tells it nothing")
    func answersReachTheDesk() async throws {
        let service = try makeService()
        let (transport, stream) = ReportTransport.make(service: service, log: .disabled)
        let taken = try DeskSamples.report(id: "report-1")
        let refused = try DeskSamples.report(id: "report-2")
        let waiting = try DeskSamples.report(id: "report-3")

        #expect(await transport.send(try item(for: taken)) == .accepted)
        await service.setError(.rateLimited(retryAfter: .seconds(30)), for: .file)
        #expect(await transport.send(try item(for: waiting)) == .rateLimited(retryAfter: .seconds(30)))
        await service.setError(.unavailable, for: .file)
        #expect(await transport.send(try item(for: waiting)) == .unavailable)
        await service.setError(.duplicate, for: .file)
        #expect(await transport.send(try item(for: refused)) == .refused)

        let expected = ReportTicket.Update(
            number: ReportTicket.Number(taken.id),
            state: .sent,
            date: clock.date,
            recordDigest: taken.recordDigest
        )
        #expect(await answers(stream, count: 2) == [.filed(taken.id, expected), .refused(refused.id, .duplicate)])
    }

    @Test("It carries only the reports' destinations, and keeps what it accepts, as an operator stores reports")
    func carriesReports() async throws {
        let (transport, _) = ReportTransport.make(service: try makeService(), log: .disabled)
        let report = try DeskSamples.report(id: "report-1")
        #expect(ReportTransport.destination(for: report.id) == "report:report-1")
        #expect(await transport.canCarry(try item(for: report)))
        var other = try item(for: report)
        other.destination = "person-1"
        #expect(await transport.canCarry(other) == false)
        #expect(transport.keepsAcceptedItems)
    }

    // MARK: Payloads

    @Test("A report reads back from its payload as it was, its evidence and answers too")
    func payloadRoundTrip() throws {
        var report = try DeskSamples.report()
        report.answers = Report.Answers(isOnBehalf: true, contact: "Call after six", links: [
            try #require(URL(string: "https://example.org/item-1"))
        ])
        report.evidence = [.message(id: try #require(ContentID(rawValue: "message-1")), proof: Data([1, 2, 3]))]
        #expect(ReportTransport.report(in: try ReportTransport.payload(for: report)) == report)
    }

    @Test("A payload it can't read, or one in a newer version, is refused, and the desk told it's an invalid report")
    func unreadablePayloads() async throws {
        let service = try makeService()
        let (transport, stream) = ReportTransport.make(service: service, log: .disabled)
        let report = try DeskSamples.report(id: "report-1")
        let json = try JSONEncoder().encode(report)
        // Version 2, in the envelope's one byte of LEB128, then the report as JSON.
        let newer = Data([0x02]) + json

        var unreadable = try item(for: report)
        unreadable.payload = Data([0x01, 0x7B])
        #expect(await transport.send(unreadable) == .refused)
        unreadable.payload = newer
        #expect(await transport.send(unreadable) == .refused)
        #expect(ReportTransport.report(in: newer) == nil)
        #expect(await service.callCount(of: .file) == 0)
        #expect(await answers(stream, count: 2) == [
            .refused(report.id, .invalidReport), .refused(report.id, .invalidReport)
        ])
    }
}

// MARK: - Through the desk

extension ReportTransportTests {
    @Test("A report the operator took is never sent again, nor fails when the outbox's week runs out")
    func acceptedIsNeverSentAgain() async throws {
        let fixture = try DeskFixture(clock: clock)
        try await fixture.desk.start()
        let ticket = try await fixture.fileAndSend(DeskSamples.report())
        // Once the report leaves the outbox, nothing waits on the clock any more.
        #expect(await eventually { fixture.clock.pendingWaits.isEmpty })

        fixture.clock.advance(by: .seconds(8 * 86_400))
        await fixture.desk.receive(ReportDeskTests.update(
            try DeskSamples.report(id: ticket.id.rawValue), .acknowledged, at: 60, clock: fixture.clock
        ))
        #expect(await fixture.ticket(ticket.id)?.state == .acknowledged)
        #expect(await fixture.service.callCount(of: .file) == 1)
    }
}
