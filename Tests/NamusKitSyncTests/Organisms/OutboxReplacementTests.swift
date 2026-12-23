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

    @Test func anItemBeingSentFinishesFirstAndTheNewerVersionGoesAfterIt() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(version("v1"))
        await waitUntil { server.heldCount == 1 }

        await outbox.add(version("v2"))
        server.releaseAll(with: .accepted)
        await outbox.settle()

        #expect(server.sentIDs == ["v1", "v2"])
        #expect(await updates.next(6) == [
            update("v1", .queued), update("v1", .sending), update("v2", .queued), update("v1", .accepted),
            update("v2", .sending), update("v2", .accepted)
        ])
    }

    @Test func anItemBeingSentThatNoTransportTakesIsReplacedWhenItsSendEnds() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(version("v1"))
        await waitUntil { server.heldCount == 1 }

        await outbox.add(version("v2"))
        server.releaseAll(with: .unavailable)
        await outbox.settle()
        clock.advance(by: .seconds(600))
        await outbox.settle()

        #expect(server.sentIDs == ["v1", "v2"])
        #expect(await outbox.state(of: "v1", to: "ana") == nil)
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
