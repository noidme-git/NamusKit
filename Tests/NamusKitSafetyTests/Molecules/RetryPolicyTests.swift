import NamusKitCore
import Testing
@testable import NamusKitSafety

/// The waits between tries come from the policy's backoff, never drop below a second or under the first wait's
/// length at the longest, and the policy gives up only when it has a limit.
struct RetryPolicyTests {
    /// The wait after `failures` failures, with the random source at `unit`.
    func delay(_ policy: SafetyAlert.RetryPolicy, after failures: Int, unit: Double = 0) -> Duration {
        policy.delay(afterFailures: failures, randomUnit: unit)
    }

    /// A policy whose waits start at `first` and double up to `longest`, with `jitter`.
    func policy(
        from first: Duration, upTo longest: Duration = .seconds(60), jitter: Double = 0
    ) -> SafetyAlert.RetryPolicy {
        SafetyAlert.RetryPolicy(backoff: Backoff(initialDelay: first, maximumDelay: longest, jitter: jitter))
    }

    @Test func theStandardWaitsDoubleFromTwoSecondsUpToAMinute() {
        let waits = (1...8).map { delay(.standard, after: $0) }
        #expect(waits == [.seconds(2), .seconds(4), .seconds(8), .seconds(16), .seconds(32), .seconds(60), .seconds(60),
                          .seconds(60)])
    }

    @Test func theStandardJitterTakesAwayUpToHalfOfEachWait() {
        #expect(delay(.standard, after: 3, unit: 0) == .seconds(8))
        #expect(delay(.standard, after: 3, unit: 0.5) == .seconds(6))
        #expect(delay(.standard, after: 3, unit: 1) == .seconds(4))
        #expect(delay(policy(from: .seconds(2)), after: 3, unit: 1) == .seconds(8))
    }

    @Test func theWaitsComeFromTheBackoff() {
        let tripling = SafetyAlert.RetryPolicy(
            backoff: Backoff(initialDelay: .seconds(3), maximumDelay: .seconds(100), multiplier: 3, jitter: 0)
        )
        let waits = (1...5).map { delay(tripling, after: $0) }
        #expect(waits == [.seconds(3), .seconds(9), .seconds(27), .seconds(81), .seconds(100)])
    }

    @Test func noWaitIsShorterThanASecond() {
        let none = policy(from: .zero, upTo: .zero)
        #expect(delay(none, after: 1) == .seconds(1))
        #expect(delay(none, after: 40) == .seconds(1))
        #expect(delay(policy(from: .seconds(-5)), after: 1) == .seconds(1))
        #expect(delay(policy(from: .milliseconds(100)), after: 1) == .seconds(1))
        // All of the jitter, taken from the first wait, still leaves a second.
        #expect(delay(policy(from: .seconds(2), jitter: 1), after: 1, unit: 1) == .seconds(1))
    }

    @Test func aLongestWaitShorterThanTheFirstCountsAsTheFirst() {
        let retry = policy(from: .seconds(10), upTo: .seconds(1))
        #expect(delay(retry, after: 1) == .seconds(10))
        #expect(delay(retry, after: 3) == .seconds(10))
    }

    @Test func manyFailuresStopAtTheLongestWait() {
        #expect(delay(.standard, after: Int.max) == .seconds(60))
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
