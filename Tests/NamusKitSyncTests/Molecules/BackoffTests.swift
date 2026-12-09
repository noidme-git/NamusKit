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
