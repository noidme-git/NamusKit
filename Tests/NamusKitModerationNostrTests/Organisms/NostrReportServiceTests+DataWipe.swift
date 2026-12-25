import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// A data wipe of the report service: its step removes the one-time keys of anonymous reports.
extension NostrReportServiceTests {
    @Test("A data wipe removes the one-time keys, and the next anonymous report is sealed by a new one")
    func aDataWipeRemovesTheOneTimeKeys() async throws {
        let harness = ReportHarness()
        let sockets = try await harness.open()
        let report = try ReportHarness.report("child-safety")
        let before = try await harness.file(report, on: sockets)
        #expect(try harness.secrets.load("moderation-nostr.one-time-keys") != nil)

        let wipe = await Self.wipe(harness.service)
        let after = try await harness.file(report, on: sockets)

        #expect(wipe.isComplete)
        let sealedBefore = try await ReportHarness.rumor(in: try #require(before.events.first)).author
        let sealedAfter = try await ReportHarness.rumor(in: try #require(after.events.first)).author
        #expect(sealedAfter != sealedBefore)
        #expect(sealedAfter != ReportHarness.reporter.publicKey)
    }

    @Test("A data wipe the secret store can't finish stays pending, to run again")
    func aDataWipeThatFailsStaysPending() async throws {
        let harness = ReportHarness()
        harness.secrets.fail([.remove], with: CoreError.deviceLocked)

        let wipe = await Self.wipe(harness.service)

        #expect(wipe.isComplete == false)
        #expect(wipe.failures.map(\.stepID) == ["moderation-nostr.reports"])
    }

    /// Runs a data wipe of `service`'s step alone.
    static func wipe(_ service: NostrReportService) async -> DataWipe.Report {
        var registry = Registry()
        service.register(into: &registry)
        return await DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore()).run()
    }
}
