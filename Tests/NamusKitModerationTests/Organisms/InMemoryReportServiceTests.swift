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

    @Test("Its catalogue is the one it was given, and it fails as scripted")
    func catalogue() async throws {
        let service = try makeService()
        #expect(try await service.catalogue() == DeskSamples.catalogue())
        await service.setError(.unavailable, for: .catalogue)
        await #expect(throws: ModerationError.unavailable) { try await service.catalogue() }
    }

    @Test("An appeal is recorded with its number and statement, and fails as scripted")
    func appeals() async throws {
        let service = try makeService()
        let number = ReportTicket.Number(try DeskSamples.report(id: "report-1").id)
        let statement = "It was a joke between friends"
        try await service.appeal(number, statement: statement)
        #expect(await service.appeals == [InMemoryReportService.Appeal(number: number, statement: statement)])

        await service.setError(.refused, for: .appeal)
        await #expect(throws: ModerationError.refused) { try await service.appeal(number, statement: "Again") }
        #expect(await service.appeals.count == 1)
    }
}
