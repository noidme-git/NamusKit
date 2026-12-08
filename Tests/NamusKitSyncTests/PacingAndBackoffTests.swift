import Foundation
import Testing
@testable import NamusKitSync

struct BackoffTests {
    private func seconds(_ duration: Duration) -> Double {
        (duration.timeInterval * 1_000).rounded() / 1_000
    }

    @Test func waitsGrowByTheMultiplierUpToTheMaximum() {
        let backoff = Outbox.Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(10), multiplier: 3, jitter: 0)

        let waits = (1...5).map { seconds(backoff.delay(beforeRetry: $0, randomUnit: 0.7)) }

        #expect(waits == [1, 3, 9, 10, 10])
    }

    @Test func jitterTakesAwayUpToItsShareOfTheWait() {
        let backoff = Outbox.Backoff(initialDelay: .seconds(8), jitter: 0.5)

        #expect(seconds(backoff.delay(beforeRetry: 1, randomUnit: 0)) == 8)
        #expect(seconds(backoff.delay(beforeRetry: 1, randomUnit: 0.5)) == 6)
        #expect(seconds(backoff.delay(beforeRetry: 1, randomUnit: 1)) == 4)
    }

    @Test func fullJitterCanTakeTheWholeWait() {
        let backoff = Outbox.Backoff(initialDelay: .seconds(8), jitter: 1)

        #expect(backoff.delay(beforeRetry: 1, randomUnit: 1) == .zero)
    }

    @Test func valuesOutOfRangeAreClamped() {
        let shrinking = Outbox.Backoff(initialDelay: .seconds(2), multiplier: 0.5, jitter: 0)
        let wild = Outbox.Backoff(initialDelay: .seconds(2), multiplier: .infinity, jitter: .nan)
        let none = Outbox.Backoff(initialDelay: .zero)
        let huge = Outbox.Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(60), jitter: 0)

        #expect(seconds(shrinking.delay(beforeRetry: 5, randomUnit: 0)) == 2)
        #expect(seconds(wild.delay(beforeRetry: 5, randomUnit: 1)) == 2)
        #expect(none.delay(beforeRetry: 3, randomUnit: 0) == .zero)
        #expect(seconds(huge.delay(beforeRetry: 5_000, randomUnit: 0)) == 60)
        #expect(seconds(huge.delay(beforeRetry: 0, randomUnit: 0)) == 1)
    }
}

struct TokenBucketTests {
    @Test func theBurstGoesAtOnce() {
        var bucket = TokenBucket(Outbox.Budget(burst: 3, perSecond: 1), at: .zero)

        #expect(bucket.take(for: .normal, at: .zero) == true)
        #expect(bucket.take(for: .normal, at: .zero) == true)
        #expect(bucket.take(for: .normal, at: .zero) == true)
        #expect(bucket.take(for: .normal, at: .zero) == false)
    }

    @Test func theBudgetRefillsAtItsRateNeverAboveTheBurst() {
        var bucket = TokenBucket(Outbox.Budget(burst: 2, perSecond: 4), at: .zero)
        #expect(bucket.take(for: .normal, at: .zero) == true)
        #expect(bucket.take(for: .normal, at: .zero) == true)

        #expect(bucket.nextSend(for: .normal, at: .zero) == .milliseconds(250))
        #expect(bucket.take(for: .normal, at: .milliseconds(249)) == false)
        #expect(bucket.take(for: .normal, at: .milliseconds(250)) == true)

        #expect(bucket.take(for: .normal, at: .seconds(60)) == true)
        #expect(bucket.take(for: .normal, at: .seconds(60)) == true)
        #expect(bucket.take(for: .normal, at: .seconds(60)) == false)
    }

    @Test func aReserveIsLeftForMoreUrgentItems() {
        var bucket = TokenBucket(Outbox.Budget(burst: 3, perSecond: 1, reserves: [.low: 1, .normal: 1]), at: .zero)

        #expect(bucket.take(for: .low, at: .zero) == true)
        #expect(bucket.take(for: .low, at: .zero) == true)
        #expect(bucket.take(for: .low, at: .zero) == false)
        #expect(bucket.take(for: .normal, at: .zero) == false)
        #expect(bucket.take(for: .high, at: .zero) == true)
        #expect(bucket.nextSend(for: .low, at: .zero) == .seconds(2))
    }

    @Test func aSendGivenBackIsThereForTheNextItemButNeverAboveTheBurst() {
        var bucket = TokenBucket(Outbox.Budget(burst: 1, perSecond: 1), at: .zero)
        #expect(bucket.take(for: .normal, at: .zero) == true)

        bucket.giveBack(at: .zero)
        bucket.giveBack(at: .zero)

        #expect(bucket.take(for: .normal, at: .zero) == true)
        #expect(bucket.take(for: .normal, at: .zero) == false)
    }

    @Test func emptyingTheBudgetLeavesOnlyTheSteadyRate() {
        var bucket = TokenBucket(Outbox.Budget(burst: 10, perSecond: 2), at: .zero)

        bucket.empty(at: .zero)

        #expect(bucket.take(for: .normal, at: .zero) == false)
        #expect(bucket.nextSend(for: .normal, at: .zero) == .milliseconds(500))
        #expect(bucket.take(for: .normal, at: .milliseconds(500)) == true)
    }

    @Test func aTimelineThatGoesBackCountsAsNoTimePassing() {
        var bucket = TokenBucket(Outbox.Budget(burst: 1, perSecond: 1), at: .seconds(10))
        #expect(bucket.take(for: .normal, at: .seconds(10)) == true)

        #expect(bucket.take(for: .normal, at: .seconds(5)) == false)
        #expect(bucket.take(for: .normal, at: .seconds(6)) == true)
    }
}

struct DeliveryStateTests {
    @Test func statesAreOrderedByHowFarAnItemHasGot() {
        let states: [DeliveryState] = [.queued, .sending, .accepted, .failed(.expired), .delivered, .read]

        #expect(states == states.sorted())
    }

    @Test func aDeliveryGoesFurtherThanAFailure() {
        #expect(max(DeliveryState.failed(.refused), .delivered) == .delivered)
        #expect(max(DeliveryState.accepted, .failed(.evicted)) == .failed(.evicted))
    }

    @Test func receiptsMoveItemsToTheirStates() {
        #expect(Outbox.Receipt.delivered.state == .delivered)
        #expect(Outbox.Receipt.read.state == .read)
    }
}
