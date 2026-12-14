import NamusKitCore
import NamusKitSync
import Testing

/// The outbox's standard policy. How a backoff grows and how its jitter works is NamusKitCore's, and tested there.
struct PolicyTests {
    @Test func theStandardPolicyTriesAgainFromASecondUpToFiveMinutesWithHalfJitter() {
        let backoff = Outbox.Policy.standard.backoff
        #expect(backoff == Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(300), multiplier: 2, jitter: 0.5))
        #expect(backoff.delay(afterFailures: 10, randomUnit: 0) == .seconds(300))
        #expect(Outbox.Policy.standard.maximumAttempts == 10)
    }
}
