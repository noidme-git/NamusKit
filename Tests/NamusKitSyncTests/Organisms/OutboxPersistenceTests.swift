import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitWire
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxPersistenceTests {
    /// An outbox's store after it added `items` it had no transport for: what a relaunch finds.
    private func storeWithUnsentItems(_ items: [Outbox.Item]) async throws -> InMemoryFileStore {
        let store = InMemoryFileStore()
        let unreachable = FakeTransport()
        unreachable.setReachable(false)
        let outbox = makeOutbox([unreachable], store: store)
        try await outbox.start()
        for item in items {
            await outbox.add(item)
        }
        await outbox.settle()
        return store
    }

    @Test func aRelaunchSendsWhatWasntAccepted() async throws {
        let store = try await storeWithUnsentItems([item("1"), item("2", to: "bo", priority: .high)])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        try await relaunched.start()
        await relaunched.settle()

        #expect(Set(server.sentIDs) == ["1", "2"])
        #expect(server.sent.first { $0.id == "2" } == item("2", to: "bo", priority: .high))
        #expect(await relaunched.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aRelaunchKeepsTheOrderItemsWereAddedIn() async throws {
        let store = try await storeWithUnsentItems([item("1"), item("2"), item("3")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["1", "2", "3"])
    }

    @Test func aRelaunchDoesntSendAcceptedItemsAgain() async throws {
        let store = InMemoryFileStore()
        let outbox = makeOutbox([FakeTransport()], store: store)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await relaunched.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aRelaunchKeepsTheRedeliveryAndExpiryClocks() async throws {
        var policy = Outbox.Policy.exact
        policy.lifetime = .seconds(5 * 86_400)
        policy.redeliveryDelay = .seconds(2 * 86_400)
        let store = InMemoryFileStore()
        let outbox = makeOutbox([FakeTransport()], store: store, policy: policy)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        let server = FakeTransport()
        let twoDaysLater = ManualClock(startDate: testStartDate.addingTimeInterval(2 * 86_400))
        let relaunched = makeOutbox([server], store: store, policy: policy, clock: twoDaysLater)
        try await relaunched.start()
        await relaunched.settle()
        #expect(server.sentIDs == ["1"])

        twoDaysLater.advance(by: .seconds(3 * 86_400))
        await relaunched.settle()
        #expect(await relaunched.state(of: "1", to: "ana") == .failed(.expired))
    }

    @Test func aRelaunchKeepsAFallbackDue() async throws {
        let store = InMemoryFileStore()
        let link = FakeTransport(keepsAcceptedItems: false)
        let unreachableServer = FakeTransport()
        unreachableServer.setReachable(false)
        let outbox = makeOutbox([link, unreachableServer], store: store)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        let server = FakeTransport()
        let later = ManualClock(startDate: testStartDate.addingTimeInterval(30))
        let relaunched = makeOutbox([FakeTransport(keepsAcceptedItems: false), server], store: store, clock: later)
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func itemsThatLeaveTheOutboxLeaveTheStore() async throws {
        let store = InMemoryFileStore()
        let clock = ManualClock()
        let outbox = makeOutbox([FakeTransport()], store: store, clock: clock)
        try await outbox.start()
        await outbox.add(item("delivered"))
        await outbox.add(item("cancelled", to: "bo"))
        await outbox.add(item("expired", to: "cy", expirationDate: testStartDate.addingTimeInterval(60)))
        await outbox.settle()
        #expect(try savedNames(in: store).count == 3)

        await outbox.acknowledge("delivered", from: "ana", as: .delivered)
        await outbox.cancel("cancelled", to: "bo")
        clock.advance(by: .seconds(60))
        await outbox.settle()

        #expect(try savedNames(in: store).isEmpty)
    }

    // MARK: Before the saved items load

    @Test func aReceiptBeforeStartRemovesTheSavedItem() async throws {
        let store = try await storeWithUnsentItems([item("1")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.acknowledge("1", from: "ana", as: .delivered)
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await relaunched.state(of: "1", to: "ana") == .delivered)
    }

    @Test func aCancellationBeforeStartRemovesTheSavedItem() async throws {
        let store = try await storeWithUnsentItems([item("1"), item("2")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.cancel("1", to: "ana")
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["2"])
    }

    @Test func cancellingADestinationBeforeStartRemovesItsSavedItems() async throws {
        let store = try await storeWithUnsentItems([item("1", to: "ana"), item("2", to: "ana"), item("3", to: "bo")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.cancelAll(to: "ana")
        await relaunched.add(item("4", to: "ana"))
        try await relaunched.start()
        await relaunched.settle()

        #expect(Set(server.sentIDs) == ["3", "4"])
        // Only the two accepted items are left saved, until their receipts come.
        #expect(try savedNames(in: store).count == 2)
    }

    @Test func anItemAddedAgainBeforeStartIsSentOnce() async throws {
        let store = try await storeWithUnsentItems([item("1")])
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        await relaunched.add(item("1"))
        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func startThrowsWhileTheStoreCantBeReadAndWorksOnceItCan() async throws {
        let store = LockableFileStore()
        let server = FakeTransport()
        let outbox = makeOutbox([server], store: store)
        await outbox.add(item("1"))

        await #expect(throws: CoreError.deviceLocked) {
            try await outbox.start()
        }
        await outbox.settle()
        #expect(server.sentIDs.isEmpty)

        store.unlock()
        try await outbox.start()
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
    }

    // MARK: Saved files

    @Test func anUnreadableSavedFileIsRemoved() async throws {
        let store = try await storeWithUnsentItems([item("1")])
        try store.save(Data([0x01, 0x05]), to: "\(outboxDirectory)/damaged")
        let server = FakeTransport()
        let relaunched = makeOutbox([server], store: store)

        try await relaunched.start()
        await relaunched.settle()

        #expect(server.sentIDs == ["1"])
        #expect(try savedNames(in: store).contains("damaged") == false)
    }

    @Test func aFileANewerVersionWroteIsKept() async throws {
        let store = InMemoryFileStore()
        try store.save(Data([0x02, 0xAA, 0xBB]), to: "\(outboxDirectory)/newer")
        let server = FakeTransport()
        let outbox = makeOutbox([server], store: store)

        try await outbox.start()
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(try savedNames(in: store) == ["newer"])
    }

    @Test func aSavedItemUnderAnotherNameIsMovedToItsOwn() async throws {
        let store = try await storeWithUnsentItems([item("1")])
        let name = EntryFiles.name(for: Key(destination: "ana", id: "1"))
        let data = try #require(try store.load("\(outboxDirectory)/\(name)"))
        try store.remove("\(outboxDirectory)/\(name)")
        try store.save(data, to: "\(outboxDirectory)/stray")
        let relaunched = makeOutbox([FakeTransport(otherwise: .refused)], store: store)

        try await relaunched.start()
        await relaunched.settle()

        #expect(try savedNames(in: store) == [name])
    }

    @Test func theOutboxKeepsToItsDirectory() async throws {
        let store = InMemoryFileStore()
        try store.save(Data("settings".utf8), to: "settings.json")
        let clock = ManualClock()
        let outbox = Outbox(
            transports: [FakeTransport(otherwise: .refused)],
            store: store,
            directory: "queues/outgoing",
            clock: clock,
            now: { clock.date }
        )
        try await outbox.start()
        await outbox.add(item("1"))

        #expect(try store.contentsOfDirectory(at: "queues/outgoing").count == 1)
        try await outbox.removeAll()
        // Its own directory goes; the one above it stays, as a directory does until it's removed itself.
        #expect(try store.contentsOfDirectory(at: "queues").isEmpty)
        #expect(try store.contentsOfDirectory(at: "") == ["queues", "settings.json"])
    }
}
