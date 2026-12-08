import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSync

/// Items that leave the outbox undelivered: cancelled, erased, or pushed out of a full destination.
@Suite(.timeLimit(.minutes(1)))
struct OutboxRemovalTests {
    // MARK: Cancelling

    @Test func aCancelledItemIsNeverSent() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])

        await outbox.add(item("1"))
        await outbox.cancel("1", to: "ana")
        try await outbox.start()
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await outbox.state(of: "1", to: "ana") == nil)
    }

    @Test func aCancelledItemWaitingForARetryIsntTriedAgain() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.refused])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        await outbox.cancel("1", to: "ana")
        clock.advance(by: .seconds(60))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func cancellingEveryItemForADestinationLeavesTheOthers() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])

        await outbox.add(item("1", to: "ana"))
        await outbox.add(item("2", to: "ana"))
        await outbox.add(item("3", to: "bo"))
        await outbox.cancelAll(to: "ana")
        try await outbox.start()
        await outbox.settle()

        #expect(server.sentIDs == ["3"])
    }

    @Test func removeAllErasesEveryItem() async throws {
        let store = InMemoryFileStore()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], store: store)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.add(item("2", to: "bo"))
        await outbox.settle()

        try await outbox.removeAll()
        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(try savedNames(in: store).isEmpty)
        #expect(await outbox.state(of: "1", to: "ana") == nil)
    }

    // MARK: Room

    @Test func aFullDestinationPushesOutItsLeastUrgentOldestItem() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        var policy = Outbox.Policy.exact
        policy.maximumItemsPerDestination = 2
        let outbox = makeOutbox([server], policy: policy)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()

        await outbox.add(item("1", priority: .high))
        await outbox.add(item("2", priority: .low))
        await outbox.add(item("3"))
        await outbox.add(item("4"))

        #expect(await updates.next(6) == [
            update("1", .queued),
            update("2", .queued),
            update("3", .queued),
            update("2", .failed(.evicted)),
            update("4", .queued),
            update("3", .failed(.evicted))
        ])
        #expect(await outbox.state(of: "1", to: "ana") == .queued)
        #expect(await outbox.state(of: "4", to: "ana") == .queued)
    }

    @Test func otherDestinationsDontCountTowardsADestinationsRoom() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        var policy = Outbox.Policy.exact
        policy.maximumItemsPerDestination = 1
        let outbox = makeOutbox([server], policy: policy)
        try await outbox.start()

        await outbox.add(item("1", to: "ana"))
        await outbox.add(item("2", to: "bo"))

        #expect(await outbox.state(of: "1", to: "ana") == .queued)
        #expect(await outbox.state(of: "2", to: "bo") == .queued)
    }
}
