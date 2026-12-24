import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxRedeliveryTests {
    /// A server that keeps items for 3 days: one more copy after 2 days, and the item given up after 5.
    private static let threeDayServerPolicy: Outbox.Policy = {
        var policy = Outbox.Policy.exact
        policy.lifetime = .seconds(5 * 86_400)
        policy.redeliveryDelay = .seconds(2 * 86_400)
        return policy
    }()

    // MARK: Redelivery

    @Test func anItemNoReceiptComesForIsSentOnceMoreAfterTheRedeliveryDelay() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], policy: Self.threeDayServerPolicy, clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        // The outbox's own timer sends the copy: nothing else runs what's due.
        #expect(await outbox.nextWake == .seconds(2 * 86_400))
        clock.advance(by: .seconds(2 * 86_400 - 1))
        await outbox.finishSends()
        #expect(server.sentIDs == ["1"])

        clock.advance(by: .seconds(1))
        #expect(await eventually { server.sentIDs.count == 2 })
        await outbox.finishSends()
        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.nextWake == .seconds(5 * 86_400))

        clock.advance(by: .seconds(2 * 86_400))
        await outbox.finishSends()
        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)

        clock.advance(by: day)
        #expect(await eventually { await outbox.state(of: "1", to: "ana") == .failed(.expired) })
        // The extra copy changed nothing a screen shows.
        #expect(await updates.next(4) == [
            update("1", .queued),
            update("1", .sending),
            update("1", .accepted),
            update("1", .failed(.expired))
        ])
    }

    @Test func aDeliveredItemIsntRedelivered() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], policy: Self.threeDayServerPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: day)
        await outbox.acknowledge("1", from: "ana", as: .delivered)
        clock.advance(by: .seconds(2 * 86_400))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func aRefusedRedeliveryIsTriedAgainWithoutFailingTheItem() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.accepted, .refused])
        var policy = Self.threeDayServerPolicy
        policy.maximumAttempts = 1
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(2 * 86_400))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1", "1"])

        clock.advance(by: day)
        await outbox.settle()
        #expect(server.sentIDs.count == 3)
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aRedeliveryGoesOnlyByATransportThatKeepsItems() async throws {
        let clock = ManualClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let server = FakeTransport()
        link.setReachable(false)
        let outbox = makeOutbox([link, server], policy: Self.threeDayServerPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        link.setReachable(true)
        clock.advance(by: .seconds(2 * 86_400))
        await outbox.settle()

        #expect(link.sentIDs.isEmpty)
        #expect(server.sentIDs == ["1", "1"])
    }

    @Test func withoutARedeliveryDelayAnAcceptedItemWaitsForItsReceiptUntilItExpires() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        var policy = Outbox.Policy.exact
        policy.lifetime = .seconds(5 * 86_400)
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(5 * 86_400 - 1))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    // MARK: Fallback

    @Test func anItemADirectLinkTookFallsBackToAServerWithoutAReceipt() async throws {
        let clock = ManualClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let server = FakeTransport()
        let outbox = makeOutbox([link, server], clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(link.sentIDs == ["1"])
        #expect(server.sentIDs.isEmpty)

        #expect(await outbox.nextWake == .seconds(30))
        clock.advance(by: .seconds(29))
        await outbox.finishSends()
        #expect(server.sentIDs.isEmpty)

        clock.advance(by: .seconds(1))
        #expect(await eventually { server.sentIDs == ["1"] })
        await outbox.finishSends()
        #expect(link.sentIDs == ["1"])

        clock.advance(by: day)
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
        #expect(await updates.next(3) == [update("1", .queued), update("1", .sending), update("1", .accepted)])
    }

    @Test func aReceiptWithinTheFallbackDelayEndsTheFallback() async throws {
        let clock = ManualClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let server = FakeTransport()
        let outbox = makeOutbox([link, server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(10))
        await outbox.acknowledge("1", from: "ana", as: .delivered)
        clock.advance(by: .seconds(60))
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
    }

    @Test func aFallbackWaitsForAServerThatCanCarryIt() async throws {
        let clock = ManualClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([link, server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(30))
        await outbox.settle()
        // The fallback goes only to a transport that keeps items, never to the link again.
        #expect(link.sentIDs == ["1"])
        #expect(server.sentIDs.isEmpty)

        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
        #expect(link.sentIDs == ["1"])
    }

    @Test func withoutATransportThatKeepsItemsADirectLinksItemWaitsForItsReceipt() async throws {
        let clock = ManualClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let outbox = makeOutbox([link], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: day)
        await outbox.settle()

        #expect(link.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }
}
