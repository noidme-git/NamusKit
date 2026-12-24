import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxSendingTests {
    // MARK: Sending once

    @Test func anItemIsQueuedSentAndAccepted() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.settle()

        #expect(await updates.next(3) == [update("1", .queued), update("1", .sending), update("1", .accepted)])
        #expect(server.sentIDs == ["1"])
        #expect(server.sent.first?.payload == Data("1".utf8))
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func anItemIsSentOnceHoweverOftenItsAdded() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.add(item("1"))
        await outbox.settle()
        await outbox.add(item("1"))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func oneIDGoesToEachOfSeveralDestinations() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(item("1", to: "ana"))
        await outbox.add(item("1", to: "bo"))
        await outbox.settle()

        #expect(Set(server.sent.map(\.destination)) == ["ana", "bo"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
        #expect(await outbox.state(of: "1", to: "bo") == .accepted)
    }

    @Test func anAcceptedItemIsNeverSentAgain() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        for _ in 0..<6 {
            clock.advance(by: day)
            await outbox.retry()
            await outbox.settle()
        }

        #expect(server.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    // MARK: Routes

    @Test func theFirstTransportThatCanCarryAnItemTakesIt() async throws {
        let link = FakeTransport()
        let server = FakeTransport()
        link.setReachable(false)
        let outbox = makeOutbox([link, server])
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.settle()

        #expect(link.sentIDs.isEmpty)
        #expect(server.sentIDs == ["1"])
    }

    @Test func transportsAreTriedInTheirOrder() async throws {
        let first = FakeTransport()
        let second = FakeTransport()
        let outbox = makeOutbox([first, second])
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.settle()

        #expect(first.sentIDs == ["1"])
        #expect(second.sentIDs.isEmpty)
    }

    @Test func aRefusalFallsBackToTheNextTransportAtOnce() async throws {
        let first = FakeTransport(outcomes: [.refused])
        let second = FakeTransport()
        let outbox = makeOutbox([first, second])
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.settle()

        #expect(first.sentIDs == ["1"])
        #expect(second.sentIDs == ["1"])
        #expect(await updates.next(3) == [update("1", .queued), update("1", .sending), update("1", .accepted)])
    }

    @Test func aRateLimitedTransportIsLeftAloneForItsWait() async throws {
        let clock = ManualClock()
        let first = FakeTransport(outcomes: [.rateLimited(retryAfter: .seconds(30))])
        let second = FakeTransport()
        let outbox = makeOutbox([first, second], clock: clock)
        try await outbox.start()

        await outbox.add(item("1", to: "ana"))
        await outbox.settle()
        await outbox.add(item("2", to: "bo"))
        await outbox.settle()

        #expect(first.sentIDs == ["1"])
        #expect(second.sentIDs == ["1", "2"])

        clock.advance(by: .seconds(30))
        await outbox.add(item("3", to: "cy"))
        await outbox.settle()

        #expect(first.sentIDs == ["1", "3"])
        #expect(second.sentIDs == ["1", "2"])
    }

    // MARK: Starting and stopping

    @Test func nothingGoesBeforeStart() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        var updates = await outbox.updates().makeAsyncIterator()

        await outbox.add(item("1"))
        await outbox.settle()
        #expect(server.sentIDs.isEmpty)
        #expect(await updates.next(1) == [update("1", .queued)])

        try await outbox.start()
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
    }

    @Test func nothingNewGoesWhileStopped() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.stop()

        await outbox.add(item("1"))
        await outbox.settle()
        #expect(server.sentIDs.isEmpty)

        try await outbox.start()
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
    }

    @Test func aSendUnderWayFinishesAfterStop() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1"))
        #expect(await eventually { server.heldCount == 1 })

        await outbox.stop()
        server.releaseAll()
        await outbox.settle()

        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    // MARK: Updates

    @Test func everyStreamGetsEveryUpdate() async throws {
        let outbox = makeOutbox([FakeTransport()])
        var first = await outbox.updates().makeAsyncIterator()
        var second = await outbox.updates().makeAsyncIterator()
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.settle()

        let expected = [update("1", .queued), update("1", .sending), update("1", .accepted)]
        #expect(await first.next(3) == expected)
        #expect(await second.next(3) == expected)
    }
}
