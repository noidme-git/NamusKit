import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

/// Copies the app asks for with `resend(to:)`, and the priority each copy goes at.
@Suite(.timeLimit(.minutes(1)))
struct OutboxResendTests {
    /// A server that keeps items for 3 days: one more copy after 2 days, and the item given up after 5.
    private static let threeDayServerPolicy: Outbox.Policy = {
        var policy = Outbox.Policy.exact
        policy.lifetime = .seconds(5 * 86_400)
        policy.redeliveryDelay = .seconds(2 * 86_400)
        return policy
    }()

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
        let clock = ManualClock()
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
        let clock = ManualClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], policy: Self.threeDayServerPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: day)
        await outbox.resend(to: "ana")
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])

        clock.advance(by: .seconds(2 * 86_400 - 1))
        await outbox.settle()
        #expect(server.sentIDs.count == 2)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs.count == 3)
    }

    @Test func resendingTriesItemsNotYetAcceptedAtOnce() async throws {
        let clock = ManualClock()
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

    @Test func aResendWhileTheFirstSendIsUnderWaySendsOnceMoreAfterIt() async throws {
        let server = FakeTransport()
        server.hold()
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1"))
        #expect(await eventually { server.heldCount == 1 })

        // The keys changed while the first copy was on its way, sealed to the old ones.
        await outbox.resend(to: "ana")
        server.releaseAll(with: .accepted)
        await outbox.finishSends()
        await outbox.settle()

        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    // MARK: Priorities

    @Test func aTransportGetsEachItemWithThePriorityOfItsSend() async throws {
        let clock = ManualClock()
        let server = FakeTransport()
        let outbox = makeOutbox([server], policy: Self.threeDayServerPolicy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1", priority: .high))
        await outbox.settle()

        await outbox.resend(to: "ana")
        await outbox.settle()
        clock.advance(by: .seconds(2 * 86_400))
        await outbox.settle()

        // The first copy at the item's own priority; another of one the server keeps, and the redelivery, at low.
        #expect(server.sent.map(\.priority) == [.high, .low, .low])
    }
}
