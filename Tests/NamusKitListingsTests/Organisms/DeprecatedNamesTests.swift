import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// The public names 0.1.0 had that this version replaced, kept for one minor as deprecated forwarders: the listing
/// report path, which now reports nothing, since a listing is reported through NamusKitModeration's report desk.
/// Delete this suite with the forwarders.
@Suite(.timeLimit(.minutes(1)))
struct DeprecatedNamesTests {
    @available(*, deprecated, message: "It checks the report path kept for one minor, which reports nothing")
    @Test("The centre's and the service's report queue nothing, send nothing, and throw unsupported")
    func reportPathReportsNothing() async throws {
        let sink = InMemoryLogSink()
        let fixture = CenterFixture(
            listings: [Samples.bicycle()], log: Log(category: "app", sink: sink, minimumLevel: .debug)
        )
        try await fixture.start()
        let report = ListingReport(listingID: Samples.bicycle().id, reasonID: "scam", details: Personal.reportDetails)

        await #expect(throws: ListingsError.unsupported) { try await fixture.center.report(report) }
        await #expect(throws: ListingsError.unsupported) {
            try await fixture.service.report(report, key: ListingWrite.ID())
        }

        #expect(await fixture.center.snapshot.writes.isEmpty)
        #expect(await fixture.service.requests.allSatisfy { $0.key == nil })
        #expect(sink.entries.contains { $0.level == .notice && $0.message.hasPrefix("Asked to report a listing") })
        #expect(sink.entries.allSatisfy { !$0.message.contains(Personal.reportDetails) })
    }
}
