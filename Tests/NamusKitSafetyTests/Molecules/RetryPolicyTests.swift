import Testing
@testable import NamusKitSafety

/// The waits between tries grow by the multiplier up to the longest, lose up to their jitter at random, never drop
/// below a second, and the policy gives up only when it has a limit.
struct RetryPolicyTests {
    /// The wait after `failures` failures, with the random source at `unit`.
    func delay(_ policy: SafetyAlert.RetryPolicy, after failures: Int, unit: Double = 0) -> Duration {
        policy.delay(afterFailures: failures, randomUnit: unit)
    }

    @Test func theWaitsDoubleFromTheFirstUpToAMinute() {
        let waits = (1...8).map { delay(.standard, after: $0) }
        #expect(waits == [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(32), .seconds(60), .seconds(60),
                          .seconds(60)])
    }

    @Test func jitterTakesAwayUpToItsShareOfEachWait() {
        #expect(delay(.standard, after: 3, unit: 0) == .seconds(8))
        #expect(delay(.standard, after: 3, unit: 0.5) == .seconds(6))
        #expect(delay(.standard, after: 3, unit: 1) == .seconds(4))
        #expect(delay(SafetyAlert.RetryPolicy(jitter: 0), after: 3, unit: 1) == .seconds(8))
        // Out-of-range jitter and random numbers are held to 0 to 1.
        #expect(delay(SafetyAlert.RetryPolicy(jitter: 5), after: 6, unit: 0.5) == .seconds(30))
        #expect(delay(SafetyAlert.RetryPolicy(jitter: .nan), after: 3, unit: 1) == .seconds(8))
        #expect(delay(.standard, after: 3, unit: -1) == .seconds(8))
        #expect(delay(.standard, after: 3, unit: .infinity) == .seconds(8))
    }

    @Test func noWaitIsShorterThanASecond() {
        let none = SafetyAlert.RetryPolicy(initialDelay: .zero, maximumDelay: .zero, jitter: 0)
        #expect(delay(none, after: 1) == .seconds(1))
        #expect(delay(none, after: 40) == .seconds(1))
        #expect(delay(SafetyAlert.RetryPolicy(initialDelay: .seconds(-5)), after: 1) == .seconds(1))
        #expect(delay(SafetyAlert.RetryPolicy(initialDelay: .milliseconds(100)), after: 1) == .seconds(1))
        // All of the jitter, taken from the first wait, still leaves a second.
        #expect(delay(SafetyAlert.RetryPolicy(jitter: 1), after: 1, unit: 1) == .seconds(1))
    }

    @Test func aMultiplierBelowOneKeepsTheWaitTheSame() {
        let policy = SafetyAlert.RetryPolicy(initialDelay: .seconds(3), multiplier: 0.5)
        #expect(delay(policy, after: 1) == .seconds(3))
        #expect(delay(policy, after: 50) == .seconds(3))
    }

    @Test func hugeGrowthOrManyFailuresStopAtTheLongestWait() {
        let fast = SafetyAlert.RetryPolicy(initialDelay: .seconds(1), maximumDelay: .seconds(30), multiplier: 1e300)
        #expect(delay(fast, after: 2) == .seconds(30))
        #expect(delay(.standard, after: Int.max) == .seconds(60))
        #expect(delay(SafetyAlert.RetryPolicy(multiplier: .nan), after: 4) == .seconds(2))
    }

    @Test func aLongestWaitShorterThanTheFirstCountsAsTheFirst() {
        let policy = SafetyAlert.RetryPolicy(initialDelay: .seconds(10), maximumDelay: .seconds(1))
        #expect(delay(policy, after: 1) == .seconds(10))
        #expect(delay(policy, after: 3) == .seconds(10))
    }

    @Test func zeroOrFewerFailuresWaitTheFirstWait() {
        #expect(delay(.standard, after: 0) == .seconds(2))
        #expect(delay(.standard, after: -4) == .seconds(2))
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
