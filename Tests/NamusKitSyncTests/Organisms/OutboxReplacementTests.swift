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

    @Test func aReplacedItemLeavesAsACancelledOneDoesOnceWithNoUpdate() async throws {
        let store = InMemoryFileStore()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], store: store)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()

        await outbox.add(version("v1"))
        await outbox.settle()
        await outbox.add(version("v2"))
        await outbox.settle()
        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()
        await outbox.acknowledge("v2", from: "ana", as: .delivered)

        #expect(await updates.next(5) == [
            update("v1", .queued), update("v2", .queued), update("v2", .sending), update("v2", .accepted),
            update("v2", .delivered)
        ])
        #expect(await outbox.state(of: "v1", to: "ana") == nil)
        #expect(try savedNames(in: store).isEmpty)
    }

    @Test func anItemBeingSentFinishesFirstAndTheNewerVersionGoesAfterIt() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(version("v1"))
        #expect(await eventually { server.heldCount == 1 })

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
        #expect(await eventually { server.heldCount == 1 })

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

    // MARK: Scope

    @Test func theSameKeyForAnotherDestinationReplacesNothing() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(version("v1", to: "ana"))
        await outbox.add(version("v2", to: "bo"))
        await outbox.settle()
        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(Set(server.sent.map { "\($0.id) for \($0.destination)" }) == ["v1 for ana", "v2 for bo"])
    }

    @Test(arguments: [(nil, nil), ("post", nil), (nil, "post"), ("post", "other")] as [(String?, String?)])
    func itemsWithoutTheSameKeyReplaceNothing(firstKey: String?, secondKey: String?) async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(version("v1", of: firstKey))
        await outbox.add(version("v2", of: secondKey))
        await outbox.settle()
        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs == ["v1", "v2"])
    }

    @Test(arguments: [(Outbox.Priority.normal, ["other", "v2"]), (.high, ["v2", "other"])])
    func theNewerVersionIsQueuedAsANewItemAtItsOwnPriority(
        priority: Outbox.Priority,
        expectedOrder: [String]
    ) async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(version("v1"))
        await outbox.add(item("other"))
        await outbox.add(version("v2", priority: priority))
        await outbox.settle()
        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs == expectedOrder)
    }

    // MARK: Relaunches

    /// A store holding `v1` at `priority`, saved by an outbox that couldn't send it.
    private func storeWithAQueuedVersion(priority: Outbox.Priority = .normal) async throws -> InMemoryFileStore {
        let store = InMemoryFileStore()
        let server = FakeTransport()
        server.setReachable(false)
        let earlier = makeOutbox([server], store: store)
        try await earlier.start()
        await earlier.add(version("v1", priority: priority))
        await earlier.settle()
        await earlier.stop()
        return store
    }

    @Test func aRelaunchedOutboxReplacesASavedItemByItsKey() async throws {
        let store = try await storeWithAQueuedVersion()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], store: store)
        try await outbox.start()

        await outbox.add(version("v2"))
        await outbox.settle()
        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs == ["v2"])
        #expect(try savedNames(in: store) == [EntryFiles.name(for: Key(destination: "ana", id: "v2"))])
    }

    @Test func anItemAddedBeforeTheSavedOnesLoadReplacesThemOnceTheyDo() async throws {
        let store = try await storeWithAQueuedVersion()
        let server = FakeTransport()
        let outbox = makeOutbox([server], store: store)

        await outbox.add(version("v2"))
        try await outbox.start()
        await outbox.settle()

        #expect(server.sentIDs == ["v2"])
        #expect(await outbox.state(of: "v1", to: "ana") == nil)
        #expect(try savedNames(in: store) == [EntryFiles.name(for: Key(destination: "ana", id: "v2"))])
    }

    /// An edit made in a run that ends before its outbox loads, as when the app closes while the device is locked,
    /// still replaces the version an earlier run saved: counted before the load, its place never ranks it below them.
    @Test(arguments: [["x"], []])
    func anEditAddedInARunThatNeverLoadedReplacesTheSavedVersion(savedFirst: [String]) async throws {
        let store = InMemoryFileStore()
        let offline = FakeTransport()
        offline.setReachable(false)
        let earlier = makeOutbox([offline], store: store)
        try await earlier.start()
        for id in savedFirst {
            await earlier.add(item(id))
        }
        await earlier.add(version("v1"))
        await earlier.settle()
        await earlier.stop()
        let neverLoaded = makeOutbox([offline], store: store)
        await neverLoaded.add(version("v2"))
        let server = FakeTransport()
        let outbox = makeOutbox([server], store: store)

        try await outbox.start()
        await outbox.settle()

        #expect(server.sentIDs == savedFirst + ["v2"])
        #expect(await outbox.state(of: "v1", to: "ana") == nil)
    }

    /// Each run that ends before its outbox loads counts its items from the first place, so across those runs only the
    /// dates the items were added tell which version is the newer: an edit a later run made replaces the version an
    /// earlier run added after something else, which its place alone would rank above the edit.
    @Test func versionsAddedInRunsThatNeverLoadedRankByWhenTheyWereAdded() async throws {
        let store = InMemoryFileStore()
        let offline = FakeTransport()
        offline.setReachable(false)
        let earlierRun = makeOutbox([offline], store: store)
        await earlierRun.add(item("x"))
        await earlierRun.add(version("v1"))
        let laterClock = ManualClock()
        laterClock.advance(by: .seconds(60))
        let laterRun = makeOutbox([offline], store: store, clock: laterClock)
        await laterRun.add(version("v2"))
        let server = FakeTransport()
        let outbox = makeOutbox([server], store: store)

        try await outbox.start()
        await outbox.settle()

        #expect(server.sentIDs == ["x", "v2"])
        #expect(await outbox.state(of: "v1", to: "ana") == nil)
    }

    /// At load, the saved version an earlier add replaces leaves before the outbox makes room, as it does when an item
    /// is added: it never pushes out the newer version, even a less urgent one, at a destination's limit.
    @Test func aSavedVersionTheLoadReplacesTakesNoRoomFromTheNewerOne() async throws {
        let store = try await storeWithAQueuedVersion(priority: .high)
        var policy = Outbox.Policy.exact
        policy.maximumItemsPerDestination = 1
        let server = FakeTransport()
        let outbox = makeOutbox([server], store: store, policy: policy)
        var updates = await outbox.updates().makeAsyncIterator()

        await outbox.add(version("v2"))
        try await outbox.start()
        await outbox.settle()

        #expect(server.sentIDs == ["v2"])
        #expect(await updates.next(3) == [update("v2", .queued), update("v2", .sending), update("v2", .accepted)])
    }
}
