import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxOrderTests {
    @Test func itemsToOneDestinationGoOneAtATimeInTheOrderTheyWereAdded() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        try await outbox.start()

        for id in ["1", "2", "3"] {
            await outbox.add(item(id))
        }
        for sentCount in 1...3 {
            #expect(await eventually { server.sentIDs.count == sentCount && server.heldCount == 1 })
            #expect(server.heldCount == 1)
            server.releaseNext()
        }
        await outbox.settle()

        #expect(server.sentIDs == ["1", "2", "3"])
    }

    @Test func itemsToDifferentDestinationsGoTogether() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(item("1", to: "ana"))
        await outbox.add(item("2", to: "bo"))
        #expect(await eventually { server.heldCount == 2 })

        #expect(Set(server.sentIDs) == ["1", "2"])
        server.releaseAll()
        await outbox.settle()
    }

    @Test func aMoreUrgentItemGoesAheadOfLessUrgentOnesWaitingForTheSameDestination() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(item("first"))
        #expect(await eventually { server.heldCount == 1 })
        await outbox.add(item("background", priority: .low))
        await outbox.add(item("later"))
        await outbox.add(item("urgent", priority: .high))
        for sentCount in 2...4 {
            server.releaseNext()
            #expect(await eventually { server.sentIDs.count == sentCount && server.heldCount == 1 })
        }
        server.releaseAll()
        await outbox.settle()

        #expect(server.sentIDs == ["first", "urgent", "later", "background"])
    }

    @Test func aRefusedItemDoesntHoldBackTheItemsBehindIt() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.refused])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.add(item("2"))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "2"])
        #expect(await outbox.state(of: "1", to: "ana") == .sending)
        #expect(await outbox.state(of: "2", to: "ana") == .accepted)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "2", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aDestinationStaysBusyUntilItsTransportReturnsEvenForAnItemThatLeft() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1"))
        #expect(await eventually { server.heldCount == 1 })

        await outbox.cancel("1", to: "ana")
        await outbox.add(item("2"))
        // The transport is still sending "1": "2" waits rather than overlap it.
        #expect(server.sentIDs == ["1"])

        server.releaseNext()
        #expect(await eventually { server.sentIDs.count == 2 && server.heldCount == 1 })
        server.releaseAll()
        await outbox.settle()

        #expect(server.sentIDs == ["1", "2"])
        #expect(await outbox.state(of: "2", to: "ana") == .accepted)
    }

    @Test func theOrderHoldsWhenTheDeviceClockIsSetBack() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let date = ManualDate()
        let clock = ManualClock()
        let outbox = Outbox(
            transports: [server],
            store: InMemoryFileStore(),
            policy: .exact,
            clock: clock,
            now: { date.now },
            randomUnit: { 0 },
            log: .disabled
        )
        try await outbox.start()
        await outbox.add(item("1"))
        date.move(by: -3_600)
        await outbox.add(item("2"))
        // Each first try meets the unreachable server, so both wait for the retry: a first try still under way once
        // the server is back would send its item, rightly, ahead of one waiting.
        await outbox.settle()

        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs == ["1", "2"])
    }
}
