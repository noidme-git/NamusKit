import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

/// What the app does before the outbox has loaded what an earlier run saved, and how the load honours it.
@Suite(.timeLimit(.minutes(1)))
struct OutboxBeforeStartTests {
    /// The store of a run in which `server` handled `items`, and what the run left due settled.
    private func storeAfterARun(
        with server: FakeTransport,
        items: [Outbox.Item],
        store: any FileStore = InMemoryFileStore(),
        policy: Outbox.Policy = .exact
    ) async throws -> any FileStore {
        let outbox = makeOutbox([server], store: store, policy: policy)
        try await outbox.start()
        for item in items {
            await outbox.add(item)
        }
        await outbox.settle()
        return store
    }

    // MARK: Adding again

    @Test func anItemAcceptedInTheLastRunAndAddedAgainBeforeStartIsntSentAgain() async throws {
        let store = try await storeAfterARun(with: FakeTransport(), items: [item("1")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)
        var updates = await relaunched.updates().makeAsyncIterator()

        await relaunched.add(item("1"))
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await relaunched.state(of: "1", to: "ana") == .accepted)
        #expect(await updates.next(1) == [update("1", .accepted)])
    }

    @Test func anItemBeingRetriedAndAddedAgainBeforeStartKeepsItsAttempts() async throws {
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 2
        let store = try await storeAfterARun(
            with: FakeTransport(otherwise: .refused),
            items: [item("1")],
            policy: policy
        )
        let server = FakeTransport(otherwise: .refused)
        let relaunched = makeOutbox([server], store: store, policy: policy)

        await relaunched.add(item("1"))
        try await relaunched.start()
        await relaunched.settle()

        // One refusal in each run: the second is the last the policy allows.
        #expect(server.sentIDs == ["1"])
        #expect(await relaunched.state(of: "1", to: "ana") == .failed(.refused))
    }

    @Test func anItemAddedAgainBeforeStartKeepsWhenItWasFirstAdded() async throws {
        var policy = Outbox.Policy.exact
        policy.lifetime = .seconds(2 * 86_400)
        let unreachable = FakeTransport()
        unreachable.setReachable(false)
        let store = try await storeAfterARun(with: unreachable, items: [item("1")], policy: policy)
        let server = FakeTransport()
        let threeDaysLater = ManualClock(startDate: testStartDate.addingTimeInterval(3 * 86_400))
        let relaunched = makeOutbox([server], store: store, policy: policy, clock: threeDaysLater)

        await relaunched.add(item("1"))
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await relaunched.state(of: "1", to: "ana") == .failed(.expired))
    }

    @Test func anItemAddedAgainWhileTheStoreIsLockedGoesOnFromItsSavedCopy() async throws {
        let store = LockableFileStore()
        store.unlock()
        _ = try await storeAfterARun(with: FakeTransport(), items: [item("1")], store: store)
        store.lock()
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)
        var updates = await relaunched.updates().makeAsyncIterator()

        await relaunched.add(item("1"))
        store.unlock()
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await updates.next(2) == [update("1", .queued), update("1", .accepted)])
    }

    @Test func itemsAddedBeforeStartGoAfterTheSavedOnes() async throws {
        let unreachable = FakeTransport()
        unreachable.setReachable(false)
        let store = try await storeAfterARun(with: unreachable, items: [item("1"), item("2")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.add(item("3"))
        try await relaunched.start()
        await relaunched.add(item("4"))
        await relaunched.settle()

        #expect(server.sentIDs == ["1", "2", "3", "4"])
    }

    /// Items added in a run that never loads keep the order they were added in: after what earlier runs saved, before
    /// what later runs add, and in every run after the one that loads them.
    @Test func itemsAddedInARunThatNeverLoadsKeepTheirPlaceInEveryLaterRun() async throws {
        let unreachable = FakeTransport()
        unreachable.setReachable(false)
        let store = try await storeAfterARun(with: unreachable, items: [item("1"), item("2")])
        let neverLoaded = makeOutbox([unreachable], store: store)
        await neverLoaded.add(item("3"))
        let loading = makeOutbox([unreachable], store: store)
        await loading.add(item("4"))
        try await loading.start()
        await loading.add(item("5"))
        await loading.settle()
        await loading.stop()
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["1", "2", "3", "4", "5"])
    }

    // MARK: Cancelling, erasing and resending

    @Test func aCancellationWhileTheStoreIsLockedIsHonouredOnceItLoads() async throws {
        let store = LockableFileStore()
        store.unlock()
        let unreachable = FakeTransport()
        unreachable.setReachable(false)
        _ = try await storeAfterARun(with: unreachable, items: [item("1"), item("2")], store: store)
        store.lock()
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.cancel("1", to: "ana")
        store.unlock()
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["2"])
        #expect(try savedNames(in: store).count == 1)
    }

    @Test func anItemCancelledAndAddedAgainBeforeStartIsSentAfresh() async throws {
        let store = try await storeAfterARun(with: FakeTransport(), items: [item("1")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.cancel("1", to: "ana")
        await relaunched.add(item("1"))
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func removingEverythingWhileTheStoreIsLockedLeavesNothingToLoadInThisRun() async throws {
        let store = LockableFileStore()
        store.unlock()
        let unreachable = FakeTransport()
        unreachable.setReachable(false)
        _ = try await storeAfterARun(with: unreachable, items: [item("1")], store: store)
        store.lock()
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await #expect(throws: CoreError.deviceLocked) {
            try await relaunched.removeAll()
        }
        store.unlock()
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs.isEmpty)
    }

    @Test func aResendBeforeStartSendsTheSavedItemsAgain() async throws {
        let store = try await storeAfterARun(with: FakeTransport(), items: [item("1", to: "ana"), item("2", to: "bo")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.resend(to: "ana")
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["1"])
        #expect(server.sent.first?.priority == .low)
    }
}
