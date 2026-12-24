import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import Testing

/// What the report service logs: how a report went and the relays' verdict, and its data wipe, never a report's words,
/// subject, number or keys.
extension LogCoverageTests {
    /// The entries the report service wrote, in order.
    var reportEntries: [Written] {
        written(under: "moderation-nostr.reports")
    }

    @Test("Filing logs how a report went and the relays' verdict, and nothing of the report")
    func reportServiceLogsVerdicts() async throws {
        let harness = ReportHarness(log: log)
        let sockets = try await harness.open()
        let report = try ReportHarness.report(
            answers: Report.Answers(contact: "the front desk", links: [URL(string: "https://example.com/proof")!]),
            evidence: [.message(id: .sample("message-7"), proof: Data("sealed".utf8))]
        )
        let refused = try ReportHarness.report(id: "report-2")

        _ = try await harness.file(report, on: sockets)
        _ = try await harness.file(refused, on: sockets, answering: [{
            ReportHarness.answer($0, isAccepted: false, "blocked: not from here")
        }])

        #expect(reportEntries == [
            Written(.info, "Sent a report privately: accepted"),
            Written(.error, "Sending a report privately came to refused (blocked)")
        ])
        let logged = sink.entries.map(\.message).joined(separator: "\n")
        for personal in [
            report.details, "the front desk", "example.com", "message-7", report.id.rawValue,
            report.ticketNumber.rawValue, refused.ticketNumber.rawValue, "not from here",
            ReportHarness.reporter.publicKey.hexEncodedString(), Samples.seller.publicKey.hexEncodedString(),
            ReportHarness.reportKey.publicKey.hexEncodedString()
        ] {
            #expect(!logged.contains(personal), "\(personal)")
        }
    }

    @Test("A report sealed again by its one-time key logs it, and one-time keys that can't be read are an error")
    func reportServiceLogsTheOneTimeKeys() async throws {
        let harness = ReportHarness(log: log)
        let sockets = try await harness.open()
        let report = try ReportHarness.report("child-safety")
        let named = try CatalogueHarness.copy(NostrReportServiceTests.childSafetyNamed)

        _ = try await harness.file(report, on: sockets)
        _ = try await harness.file(report, copies: [named], on: sockets)
        harness.secrets.fail([.load], with: CoreError.deviceLocked)
        let another = try ReportHarness.report("child-safety", id: "report-2")
        _ = try await harness.file(another, on: sockets, answering: [])

        #expect(reportEntries == [
            Written(.info, "Sent a report privately: accepted"),
            Written(
                .notice,
                "A report filed anonymously is sealed by its one-time key again, though its reason no longer is"
            ),
            Written(.info, "Sent a report privately: accepted"),
            Written(.error, "Couldn't read or keep the one-time keys of anonymous reports: CoreError.deviceLocked")
        ])
    }

    @Test("A data wipe logs the one-time keys' removal, and a secret store that can't remove them as an error")
    func reportServiceWipeLogs() async {
        let harness = ReportHarness(log: log)
        var registry = Registry()
        harness.service.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(), journal: InMemoryKeyValueStore())
        harness.secrets.fail([.remove], with: CoreError.deviceLocked)

        _ = await wipe.run()
        harness.secrets.stopFailing()
        _ = await wipe.resume()

        #expect(reportEntries == [
            Written(.error, """
            Couldn't remove the one-time keys of anonymous reports, for a data wipe: CoreError.deviceLocked
            """),
            Written(.info, "Removed the one-time keys of anonymous reports, for a data wipe")
        ])
    }
}
