import Foundation
import Testing
@testable import NamusKitSync

@Suite(.timeLimit(.minutes(1)))
struct OutboxRetryTests {
    // MARK: Refusals

    @Test func aRefusedItemIsTriedAgainAfterTheBackoff() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.refused])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .sending)

        clock.advance(by: .milliseconds(999))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        clock.advance(by: .milliseconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func theBackoffGrowsWithEachRefusal() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.refused, .refused, .refused])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        // Retries come 1, 2 and 4 seconds after each refusal.
        var sendCounts: [Int] = []
        for _ in 0..<7 {
            clock.advance(by: .seconds(1))
            await outbox.settle()
            sendCounts.append(server.sentIDs.count)
        }

        #expect(sendCounts == [2, 2, 3, 3, 3, 3, 4])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func anItemFailsOnceTheTransportsHaveRefusedItTheMostTimes() async throws {
        let clock = TestClock()
        let server = FakeTransport(otherwise: .refused)
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 3
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(1))
        await outbox.settle()
        clock.advance(by: .seconds(2))
        await outbox.settle()

        #expect(server.sentIDs == ["1", "1", "1"])
        #expect(await updates.next(3) == [update("1", .queued), update("1", .sending), update("1", .failed(.refused))])

        clock.advance(by: day)
        await outbox.settle()
        #expect(server.sentIDs.count == 3)
    }

    @Test func eachTransportThatRefusesIsOneAttempt() async throws {
        let first = FakeTransport(otherwise: .refused)
        let second = FakeTransport(otherwise: .refused)
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 1
        let outbox = makeOutbox([first, second], policy: policy)
        try await outbox.start()

        await outbox.add(item("1"))
        await outbox.settle()

        // Both refused within one try, which counts once and fails the item.
        #expect(first.sentIDs == ["1"])
        #expect(second.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .failed(.refused))
    }

    // MARK: Rate limits

    @Test func aRateLimitedItemWaitsForTheTransportAndDoesntCountAsAnAttempt() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.rateLimited(retryAfter: .seconds(10))])
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 1
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(9))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .sending)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aRetryDoesntCutARateLimitShort() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.rateLimited(retryAfter: .seconds(10))])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(5))
        await outbox.retry()
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        clock.advance(by: .seconds(5))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])
    }

    @Test func aRateLimitWithoutAWaitLeavesTheTransportAloneForTheFirstBackoff() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.rateLimited(retryAfter: nil)])
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .milliseconds(999))
        await outbox.settle()
        #expect(server.sentIDs == ["1"])

        clock.advance(by: .milliseconds(1))
        await outbox.settle()
        #expect(server.sentIDs == ["1", "1"])
    }

    // MARK: No transport

    @Test func anItemNoTransportCanCarryWaitsWithoutBeingSent() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(60))
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await outbox.state(of: "1", to: "ana") == .queued)
        #expect(await updates.next(1) == [update("1", .queued)])
    }

    @Test func aRetryTriesAWaitingItemAtOnce() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    @Test func aRetryForOneDestinationLeavesTheOthersWaiting() async throws {
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server])
        try await outbox.start()
        await outbox.add(item("1", to: "ana"))
        await outbox.add(item("2", to: "bo"))
        await outbox.settle()

        server.setReachable(true)
        await outbox.retry(for: "bo")
        await outbox.settle()

        #expect(server.sentIDs == ["2"])
    }

    @Test func aWaitingItemIsLookedAtAgainAfterTheBackoff() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        server.setReachable(true)
        clock.advance(by: .seconds(1))
        await outbox.settle()

        #expect(server.sentIDs == ["1"])
    }

    @Test func waitingForATransportDoesntCountAsAnAttempt() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        server.setReachable(false)
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 1
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        for _ in 0..<20 {
            await outbox.retry()
            await outbox.settle()
        }

        server.setReachable(true)
        await outbox.retry()
        await outbox.settle()

        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }

    // MARK: Expiry

    @Test func anItemThatIsNeverAcceptedExpires() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], clock: clock)
        var updates = await outbox.updates().makeAsyncIterator()
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(7 * 86_400 - 1))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .queued)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(await updates.next(2) == [update("1", .queued), update("1", .failed(.expired))])
    }

    @Test func anAcceptedItemExpiresUndelivered() async throws {
        let clock = TestClock()
        let outbox = makeOutbox([FakeTransport()], clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()

        clock.advance(by: .seconds(7 * 86_400))
        await outbox.settle()

        #expect(await outbox.state(of: "1", to: "ana") == .failed(.expired))
    }

    @Test func anItemExpiresByItsOwnExpirationDate() async throws {
        let clock = TestClock()
        let server = FakeTransport()
        server.setReachable(false)
        let outbox = makeOutbox([server], clock: clock)
        try await outbox.start()
        await outbox.add(item("1", expirationDate: testStartDate.addingTimeInterval(60)))
        await outbox.settle()

        clock.advance(by: .seconds(59))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .queued)

        clock.advance(by: .seconds(1))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .failed(.expired))
    }

    @Test func anItemAddedPastItsExpirationDateFailsWithoutBeingSent() async throws {
        let server = FakeTransport()
        let outbox = makeOutbox([server])
        try await outbox.start()

        await outbox.add(item("1", expirationDate: testStartDate.addingTimeInterval(-1)))
        await outbox.settle()

        #expect(server.sentIDs.isEmpty)
        #expect(await outbox.state(of: "1", to: "ana") == .failed(.expired))
    }

    @Test func aFailedItemAddedAgainIsSentAfresh() async throws {
        let clock = TestClock()
        let server = FakeTransport(outcomes: [.refused])
        var policy = Outbox.Policy.exact
        policy.maximumAttempts = 1
        let outbox = makeOutbox([server], policy: policy, clock: clock)
        try await outbox.start()
        await outbox.add(item("1"))
        await outbox.settle()
        #expect(await outbox.state(of: "1", to: "ana") == .failed(.refused))

        await outbox.add(item("1"))
        await outbox.settle()

        #expect(server.sentIDs == ["1", "1"])
        #expect(await outbox.state(of: "1", to: "ana") == .accepted)
    }
}
