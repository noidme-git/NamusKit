import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// The catalogue a report is checked against and the report key it goes to come from one read of the operator's
/// signed copy.
extension NostrReportServiceTests {
    @Test("A report goes to the key its catalogue announced, though a data wipe forgot that copy while it was read")
    func theKeyComesWithTheCatalogue() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let announced = PrivateKey(testSeed: "announced-report-key")
        let rotated = PrivateKey(testSeed: "rotated-report-key")
        let service = harness.service
        let report = try ReportHarness.report()
        let filing = Task { try await service.file(report) }
        let (id, _) = try await harness.catalogueRelay.nextRequest(on: sockets.catalogue)

        // The app's data wipe forgets the copy being read; a later read finds a newer one, announcing another key.
        #expect(await Self.wipe(harness.catalogueSource).isComplete)
        let newer = try Self.copy(announcing: rotated, age: 30)
        let laterReads = Task { [relay = harness.catalogueRelay] in
            while let request = try? await relay.nextRequest(on: sockets.catalogue) {
                sockets.catalogue.answer(request.id, with: [newer])
            }
        }
        defer { laterReads.cancel() }
        sockets.catalogue.answer(id, with: [try Self.copy(announcing: announced, age: 60)])
        let wrap = try await ReportHarness.nextEvent(on: sockets.operatorRelay)
        sockets.operatorRelay.deliver(ReportHarness.accepted(wrap))
        _ = try await filing.value

        #expect(wrap.tags(named: "p").map(\.value) == [announced.publicKey.hexEncodedString()])
    }

    /// The operator's catalogue, signed `age` seconds before the samples' moment, announcing `key` for reports.
    static func copy(announcing key: PrivateKey, age: TimeInterval) throws -> Event {
        try CatalogueHarness.copy(age: age, tags: [Event.Tag("report-key", [key.publicKey.hexEncodedString()])])
    }

    /// Runs a data wipe of `source`'s step alone.
    static func wipe(_ source: CatalogueSource) async -> DataWipe.Report {
        var registry = Registry()
        source.register(into: &registry)
        return await DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore()).run()
    }
}
