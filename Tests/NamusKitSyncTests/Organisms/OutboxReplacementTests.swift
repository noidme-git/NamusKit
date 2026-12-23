import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

/// Items that take the place of a queued one with the same replacement key, as an edit made offline takes the place
/// of the version it edits.
@Suite(.timeLimit(.minutes(1)))
struct OutboxReplacementTests {
    /// A version of something the app edits: the item `id`, under the replacement key `key`, with its ID as payload.
    private func version(
        _ id: String,
        of key: String? = "post",
        to destination: String = "ana",
        priority: Outbox.Priority = .normal
    ) -> Outbox.Item {
        Outbox.Item(id: id, destination: destination, payload: Data(id.utf8), priority: priority, replacementKey: key)
    }

    // MARK: Replacing

    @Test func aNewerVersionReplacesTheQueuedOne() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(version("v1"))
        await outbox.settle()
        await outbox.add(version("v2"))
        await outbox.settle()
        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs == ["v2"])
        #expect(await outbox.state(of: "v2", to: "ana") == .accepted)
    }

    @Test func anAcceptedItemIsNeverReplaced() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(version("v1"))
        await outbox.settle()
        await outbox.add(version("v2"))
        await outbox.settle()

        #expect(server.sentIDs == ["v1", "v2"])
        #expect(await outbox.state(of: "v1", to: "ana") == .accepted)
    }
}
