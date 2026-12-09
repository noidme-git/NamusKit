import Testing
@testable import NamusKitSafety

/// The waits between tries grow by the multiplier up to the longest, and the policy gives up only when it has a limit.
struct RetryPolicyTests {
    @Test func theWaitsDoubleFromTheFirstUpToAMinute() {
        let policy = SafetyAlert.RetryPolicy.standard
        let waits = (1...8).map { policy.delay(afterFailures: $0) }
        #expect(waits == [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(32), .seconds(60), .seconds(60),
                          .seconds(60)])
    }

    @Test func aMultiplierBelowOneKeepsTheWaitTheSame() {
        let policy = SafetyAlert.RetryPolicy(initialDelay: .seconds(3), multiplier: 0.5)
        #expect(policy.delay(afterFailures: 1) == .seconds(3))
        #expect(policy.delay(afterFailures: 50) == .seconds(3))
    }

    @Test func hugeGrowthOrManyFailuresStopAtTheLongestWait() {
        let fast = SafetyAlert.RetryPolicy(initialDelay: .seconds(1), maximumDelay: .seconds(30), multiplier: 1e300)
        #expect(fast.delay(afterFailures: 2) == .seconds(30))
        #expect(SafetyAlert.RetryPolicy.standard.delay(afterFailures: Int.max) == .seconds(60))
        #expect(SafetyAlert.RetryPolicy(multiplier: .nan).delay(afterFailures: 4) == .seconds(2))
    }

    @Test func aLongestWaitShorterThanTheFirstCountsAsTheFirst() {
        let policy = SafetyAlert.RetryPolicy(initialDelay: .seconds(10), maximumDelay: .seconds(1))
        #expect(policy.delay(afterFailures: 1) == .seconds(10))
        #expect(policy.delay(afterFailures: 3) == .seconds(10))
    }

    @Test func zeroOrFewerFailuresWaitTheFirstWait() {
        #expect(SafetyAlert.RetryPolicy.standard.delay(afterFailures: 0) == .seconds(2))
        #expect(SafetyAlert.RetryPolicy.standard.delay(afterFailures: -4) == .seconds(2))
    }

    @Test func withoutALimitItNeverGivesUp() {
        #expect(SafetyAlert.RetryPolicy.standard.allowsRetry(afterFailures: 1_000_000))
    }

    @Test func withALimitItGivesUpAfterThatManyTries() {
        let policy = SafetyAlert.RetryPolicy(maximumAttempts: 3)
        #expect(policy.allowsRetry(afterFailures: 1))
        #expect(policy.allowsRetry(afterFailures: 2))
        #expect(policy.allowsRetry(afterFailures: 3) == false)
    }

    @Test func aLimitBelowOneCountsAsOneTry() {
        #expect(SafetyAlert.RetryPolicy(maximumAttempts: 0).allowsRetry(afterFailures: 1) == false)
        #expect(SafetyAlert.RetryPolicy(maximumAttempts: -2).allowsRetry(afterFailures: 1) == false)
    }
}
