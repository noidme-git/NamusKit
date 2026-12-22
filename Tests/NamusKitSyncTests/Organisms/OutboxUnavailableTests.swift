import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitSync

/// Tries that don't count towards the most attempts: a transport that couldn't send just then, or was rate limited.
@Suite(.timeLimit(.minutes(1)))
struct OutboxUnavailableTests {
    @Test func anUnavailableTransportDoesntUseUpTheAttempts() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.unavailable, .unavailable])
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 1
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .sending)

        clock.advance(by: .seconds(2))
        await outbox.settle()

        #expect(server.sentIDs == ["1", "1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aTryWhereOneTransportRefusedAndAnotherWasRateLimitedDoesntCount() async throws {
        let first = FakeTransport(outcomes: [.refused])
        let second = FakeTransport(outcomes: [.rateLimited(retryAfter: .seconds(5))])
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 1
        let outbox = makeOutbox([first, second], policy: policy)
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.settle()

        #expect(await outbox.state(of: "1", to: "ana") == .sending)
    }

    @Test func aRetryLeavesTheBackoffAfterARefusalInPlace() async throws {
        let clock = ManualClock()
        let server = FakeTransport(outcomes: [.refused])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        await outbox.retry()
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])
    }

    @Test func aRetryTriesAnItemATransportCouldntSendAtOnce() async throws {
        let server = FakeTransport(outcomes: [.unavailable])
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }
}
