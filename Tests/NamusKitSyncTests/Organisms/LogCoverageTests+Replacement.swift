import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSync

// MARK: - Replacing

extension LogCoverageTests {
    @Test func aReplacementLogsOnlyHowManyItemsItTookOut() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()

        for id in ["first-alice", "second-alice"] {
            await outbox.add(
                Outbox.Item(id: id, destination: "alice", payload: Data("alice".utf8), replacementKey: "post-alice")
            )
            await outbox.settle()
        }

        let replacements = sink.entries.filter { $0.message.hasPrefix("Replaced") }
        #expect(replacements.map(\.message) == ["Replaced 1 items not yet accepted with a newer version"])
        expectEntry(.info, "Replaced 1 items not yet accepted with a newer version")
        expectNothingPersonal()
    }
}
