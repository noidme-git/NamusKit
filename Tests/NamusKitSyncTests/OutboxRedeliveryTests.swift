import Foundation
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxRedeliveryTests {
    /// A server that keeps items for a week: one more copy after 6 days, and the item given up after 13.
    private static let weekLongServerPolicy: Outbox.Policy = {
        var policy = Outbox.Policy.exact
        policy.expiry = .seconds(13 * 86_400)
        policy.redeliveryDelay = .seconds(6 * 86_400)
        return policy
    }()

    // MARK: Redelivery

    @Test func anItemNoReceiptComesForIsSentOnceMoreAfterTheRedeliveryDelay() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], policy: Self.weekLongServerPolicy, clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(6 * 86_400 - 1))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])

        clock.advance(by: .seconds(6 * 86_400))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)

        clock.advance(by: day)
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .failed(.expired))
        // The extra copy changed nothing a screen shows.
        #expect(await updates.next(4) == [
            update("1", .queued),
            update("1", .sending),
            update("1", .accepted),
            update("1", .failed(.expired)),
        ])
    }

    @Test func aDeliveredItemIsntRedelivered() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], policy: Self.weekLongServerPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: day)
        await outbox.acknowledge("1", from: "ana", as: .delivered)
        clock.advance(by: .seconds(6 * 86_400))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func aRefusedRedeliveryIsTriedAgainWithoutFailingTheItem() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.accepted, .refused])
        var policy = Self.weekLongServerPolicy
        policy.maximumAttempts = 1
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(6 * 86_400))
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
        let clock = TestClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let server = FakeTransport()
        link.setReachable(false)
        let outbox = makeOutbox([link, server], policy: Self.weekLongServerPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        link.setReachable(true)
        clock.advance(by: .seconds(6 * 86_400))
        await outbox.settle()

        #expect(link.sentIDs.isEmpty)
        #expect(server.sentIDs == ["1", "1"])
    }

    @Test func withoutARedeliveryDelayAnAcceptedItemWaitsForItsReceiptUntilItExpires() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        var policy = Outbox.Policy.exact
        policy.expiry = .seconds(13 * 86_400)
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(13 * 86_400 - 1))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    // MARK: Fallback

    @Test func anItemADirectLinkTookFallsBackToAServerWithoutAReceipt() async throws {
        let clock = TestClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let server = FakeTransport()
        let outbox = makeOutbox([link, server], clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(link.sentIDs == ["1"])
        #expect(server.sentIDs.isEmpty)

        clock.advance(by: .seconds(29))
        await outbox.settle()
        #expect(server.sentIDs.isEmpty)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
        #expect(link.sentIDs == ["1"])

        clock.advance(by: day)
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
        #expect(await updates.next(3) == [update("1", .queued), update("1", .sending), update("1", .accepted)])
    }

    @Test func aReceiptWithinTheFallbackDelayEndsTheFallback() async throws {
        let clock = TestClock()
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
        let clock = TestClock()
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
        let clock = TestClock()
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

    // MARK: Resending

    @Test func resendingSendsAnAcceptedItemOnceMore() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        await outbox.resend(to: "ana")
        await outbox.settle()

        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func resendingGoesByALinkThatCameUpWithoutAnotherServerCopy() async throws {
        let clock = TestClock()
        let link = FakeTransport(keepsAcceptedItems: false)
        let server = FakeTransport()
        link.setReachable(false)
        let outbox = makeOutbox([link, server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        link.setReachable(true)
        await outbox.resend(to: "ana")
        await outbox.settle()
        clock.advance(by: day)
        await outbox.settle()

        // The server still holds its copy, so the link's needs no backing up.
        #expect(link.sentIDs == ["1"])
        #expect(server.sentIDs == ["1"])
    }

    @Test func resendingRestartsTheRedeliveryClock() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], policy: Self.weekLongServerPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(3 * 86_400))
        await outbox.resend(to: "ana")
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])

        clock.advance(by: .seconds(6 * 86_400 - 1))
        await outbox.settle()
        #expect(server.sentIDs.count == 2)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs.count == 3)
    }

    @Test func resendingTriesItemsNotYetAcceptedAtOnce() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.refused])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        await outbox.resend(to: "ana")
        await outbox.settle()

        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func resendingLeavesOtherDestinationsAlone() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1", to: "ana"))
        await outbox.add(item("2", to: "bo"))
        await outbox.settle()

        await outbox.resend(to: "bo")
        await outbox.settle()

        #expect(server.sentIDs.sorted() == ["1", "2", "2"])
    }
}
