import NamusKitAPI
@testable import NamusKitRealtime
import Testing

struct ReconnectDelayTests {
    private let policy = RetryPolicy(
        maximumAttempts: .max,
        initialDelay: .seconds(1),
        maximumDelay: .seconds(30),
        multiplier: 2,
        jitter: 0.5
    )

    @Test(arguments: zip(1...7, [1, 2, 4, 8, 16, 30, 30]))
    func theWaitDoublesUpToTheMaximum(failures: Int, seconds: Int) {
        #expect(policy.reconnectDelay(afterFailures: failures, randomUnit: 0) == .seconds(seconds))
    }

    @Test func jitterTakesAwayUpToItsShare() {
        #expect(policy.reconnectDelay(afterFailures: 3, randomUnit: 1) == .seconds(2))
        #expect(policy.reconnectDelay(afterFailures: 3, randomUnit: 0.5) == .seconds(3))
    }

    @Test func fullJitterCanWaitNoTimeAtAll() {
        var policy = policy
        policy.jitter = 1
        #expect(policy.reconnectDelay(afterFailures: 2, randomUnit: 1) == .zero)
    }

    @Test func outOfRangeValuesAreClamped() {
        var policy = policy
        policy.jitter = 7
        #expect(policy.reconnectDelay(afterFailures: 1, randomUnit: 2) == .zero)
        policy.jitter = .nan
        #expect(policy.reconnectDelay(afterFailures: 1, randomUnit: .infinity) == .seconds(1))
        policy.multiplier = 0.5
        #expect(policy.reconnectDelay(afterFailures: 4, randomUnit: 0) == .seconds(1))
        policy.multiplier = .infinity
        #expect(policy.reconnectDelay(afterFailures: 4, randomUnit: 0) == .seconds(1))
    }

    @Test func noInitialDelayMeansNoWait() {
        var policy = policy
        policy.initialDelay = .zero
        #expect(policy.reconnectDelay(afterFailures: 5, randomUnit: 0) == .zero)
    }

    @Test func aHugeNumberOfFailuresStaysAtTheMaximum() {
        #expect(policy.reconnectDelay(afterFailures: 10_000, randomUnit: 0) == .seconds(30))
    }
}
