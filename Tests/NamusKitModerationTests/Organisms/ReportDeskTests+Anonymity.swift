import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import Testing

/// A report filed under an anonymous reason is marked so as it's filed, so how it's sent is settled then, never by a
/// later catalogue.
extension ReportDeskTests {
    @Test("A report filed under an anonymous reason goes marked anonymous, and one under another reason doesn't")
    func anAnonymousReasonMarksTheReport() async throws {
        let quiet = ReportCatalogue.Reason(id: try DeskSamples.reasonID("quiet"), title: "Quiet", isAnonymous: true)
        let spam = ReportCatalogue.Reason(id: try DeskSamples.reasonID("spam"), title: "Spam")
        let catalogue = ReportCatalogue(
            version: 1, issuedDate: Date(timeIntervalSince1970: 1_700_000_000), reasons: [quiet, spam]
        )
        let clock = ManualClock()
        let service = InMemoryReportService(catalogue: catalogue, now: { clock.date })
        let desk = ReportDesk(
            service: service, catalogueSource: { catalogue }, store: InMemoryFileStore(), clock: clock,
            now: { clock.date }
        )
        try await desk.start()

        _ = try await desk.file(try DeskSamples.report(id: "report-quiet", for: "quiet"))
        _ = try await desk.file(try DeskSamples.report(id: "report-spam", for: "spam"))

        #expect(await eventually { await service.reports.count == 2 })
        #expect(await service.reports.map { "\($0.id.rawValue): \($0.isAnonymous)" } == [
            "report-quiet: true", "report-spam: false"
        ])
    }
}
