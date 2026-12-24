import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxReceiptTests {
    /// An outbox that has sent the item "1" to "ana", with a stream of its updates from then on.
    private func sentOutbox(
        _ transports: [any Outbox.Transport] = [FakeTransport()],
        clock: ManualClock = ManualClock()
    ) async throws -> (Outbox, AsyncStream<Outbox.Update>) {
        let outbox = makeOutbox(transports, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        return (outbox, await outbox.updates())
    }

    @Test func aDeliveryReceiptMovesAnItemToDelivered() async throws {
        let (outbox, stream) = try await sentOutbox()
        var updates = stream.makeAsyncIterator()

        await outbox.acknowledge("1", from: "ana", as: .delivered)

        #expect(await updates.next(1) == [update("1", .delivered)])
        #expect(await outbox.state(of: "1", to: "ana") == .delivered)
    }

    @Test func aReadReceiptAfterADeliveryReceiptMovesItToRead() async throws {
        let (outbox, stream) = try await sentOutbox()
        var updates = stream.makeAsyncIterator()

        await outbox.acknowledge("1", from: "ana", as: .delivered)
        await outbox.acknowledge("1", from: "ana", as: .read)

        #expect(await updates.next(2) == [update("1", .delivered), update("1", .read)])
        #expect(await outbox.state(of: "1", to: "ana") == .read)
    }

    @Test func aReceiptThatRepeatsChangesNothing() async throws {
        let (outbox, stream) = try await sentOutbox()
        var updates = stream.makeAsyncIterator()

        await outbox.acknowledge("1", from: "ana", as: .delivered)
        await outbox.acknowledge("1", from: "ana", as: .delivered)
        await outbox.acknowledge("1", from: "ana", as: .read)

        // The repeat published nothing: the next update is the read.
        #expect(await updates.next(2) == [update("1", .delivered), update("1", .read)])
    }

    @Test func aDeliveryReceiptAfterAReadReceiptChangesNothing() async throws {
        let (outbox, stream) = try await sentOutbox()
        var updates = stream.makeAsyncIterator()

        await outbox.acknowledge("1", from: "ana", as: .read)
        await outbox.acknowledge("1", from: "ana", as: .delivered)
        await outbox.acknowledge("2", from: "ana", as: .delivered)

        #expect(await updates.next(2) == [update("1", .read), update("2", .delivered)])
        #expect(await outbox.state(of: "1", to: "ana") == .read)
    }

    @Test func aReceiptFromAnotherDestinationLeavesTheItemAlone() async throws {
        let (outbox, stream) = try await sentOutbox()
        var updates = stream.makeAsyncIterator()

        await outbox.acknowledge("1", from: "bo", as: .delivered)

        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
        // Reported as bo's own item, for the app to match against what it sent to bo.
        #expect(await updates.next(1) == [update("1", .delivered, to: "bo")])
    }

    @Test func aReceiptBeforeTheItemIsAddedMarksItDeliveredWithoutSendingIt() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()
        var updates = await outbox.updates().makeAsyncIterator()

        await outbox.acknowledge("1", from: "ana", as: .delivered)
        await outbox.add(item("1"))
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await updates.next(2) == [update("1", .delivered), update("1", .delivered)])
        #expect(await outbox.state(of: "1", to: "ana") == .delivered)
    }

    @Test func aReceiptStopsAnItemFromBeingTriedAgain() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.refused])
        let (outbox, _) = try await sentOutbox([server], clock: clock)
        #expect(await outbox.state(of: "1", to: "ana") == .sending)

        await outbox.acknowledge("1", from: "ana", as: .delivered)
        clock.advance(by: .seconds(60))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .delivered)
    }

    @Test func aReceiptForAnItemBeingSentEndsItsSend() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1"))
        #expect(await eventually { server.heldCount == 1 })

        await outbox.acknowledge("1", from: "ana", as: .delivered)
        server.releaseAll(with: .refused)
        await outbox.settle()

        #expect(await outbox.state(of: "1", to: "ana") == .delivered)
        #expect(server.sentIDs == ["1"])
    }

    @Test func aReceiptForAFailedItemStillCounts() async throws {
        let clock = ManualClock()
        let (outbox, stream) = try await sentOutbox(clock: clock)
        var updates = stream.makeAsyncIterator()

        clock.advance(by: .seconds(7 * 86_400))
        await outbox.settle()
        await outbox.acknowledge("1", from: "ana", as: .delivered)

        #expect(await updates.next(2) == [update("1", .failed(.expired)), update("1", .delivered)])
        #expect(await outbox.state(of: "1", to: "ana") == .delivered)
    }

    @Test func aReceiptForAnItemTheOutboxNeverHeldIsReported() async throws {
        let outbox = makeOutbox([FakeTransport()])
        var updates = await outbox.updates().makeAsyncIterator()

        await outbox.acknowledge("sent-before-a-relaunch", from: "ana", as: .read)

        #expect(await updates.next(1) == [update("sent-before-a-relaunch", .read)])
        #expect(await outbox.state(of: "sent-before-a-relaunch", to: "ana") == .read)
    }

    @Test func aReceiptLeavesNoSavedCopy() async throws {
        let store = InMemoryFileStore()
        let outbox = makeOutbox([FakeTransport()], store: store)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(try savedNames(in: store).count == 1)

        await outbox.acknowledge("1", from: "ana", as: .delivered)

        #expect(try savedNames(in: store).isEmpty)
    }

    @Test func theOutboxForgetsTheOldestOutcomesFirst() async throws {
        let outbox = makeOutbox([FakeTransport()])
        let count = Outbox.rememberedOutcomeCount

        for number in 0...count {
            await outbox.acknowledge("\(number)", from: "ana", as: .delivered)
        }

        #expect(await outbox.state(of: "0", to: "ana") == nil)
        #expect(await outbox.state(of: "1", to: "ana") == .delivered)
        #expect(await outbox.state(of: "\(count)", to: "ana") == .delivered)
    }
}
