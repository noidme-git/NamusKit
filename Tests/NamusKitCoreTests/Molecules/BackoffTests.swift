import NamusKitCore
import Testing

/// The waits before trying again: they grow from the first by the multiplier up to the longest, the jitter takes away
/// up to its share of each by the random number the caller passes, and values out of range are held in it.
struct BackoffTests {
    @Test(arguments: zip(1...7, [1, 2, 4, 8, 16, 30, 30]))
    func theWaitsDoubleUpToTheLongest(failures: Int, seconds: Int) {
        let backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(30))
        #expect(backoff.delay(afterFailures: failures, randomUnit: 0) == .seconds(seconds))
    }

    @Test func theWaitsGrowByTheMultiplier() {
        let backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(10), multiplier: 3, jitter: 0)
        let waits = (1...5).map { backoff.delay(afterFailures: $0, randomUnit: 0.7) }
        #expect(waits == [.seconds(1), .seconds(3), .seconds(9), .seconds(10), .seconds(10)])
    }

    @Test(arguments: zip([0, 0.5, 1], [8, 6, 4]))
    func halfJitterTakesAwayUpToHalfOfEachWait(randomUnit: Double, seconds: Int) {
        let backoff = Backoff(initialDelay: .seconds(8), maximumDelay: .seconds(60), jitter: 0.5)
        #expect(backoff.delay(afterFailures: 1, randomUnit: randomUnit) == .seconds(seconds))
    }

    @Test func fullJitterWaitsFromNothingUpToTheWholeWait() {
        let backoff = Backoff(initialDelay: .seconds(8), maximumDelay: .seconds(60), jitter: 1)
        #expect(backoff.delay(afterFailures: 1, randomUnit: 0) == .seconds(8))
        #expect(backoff.delay(afterFailures: 1, randomUnit: 0.25) == .seconds(6))
        #expect(backoff.delay(afterFailures: 1, randomUnit: 1) == .zero)
    }

    @Test func theJitterTakesItsShareOfTheLongestWaitToo() {
        let backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(4), jitter: 0.5)
        #expect(backoff.delay(afterFailures: 5, randomUnit: 1) == .seconds(2))
    }

    @Test func theDefaultsDoubleEachWaitWithHalfJitter() {
        let backoff = Backoff(initialDelay: .seconds(2), maximumDelay: .seconds(60))
        #expect(backoff.multiplier == 2)
        #expect(backoff.jitter == 0.5)
        #expect(backoff.delay(afterFailures: 3, randomUnit: 1) == .seconds(4))
    }

    @Test func aMultiplierBelowOneOrNotFiniteKeepsEveryWaitAtTheFirst() {
        for multiplier in [0.5, 0, -2, .infinity, .nan] {
            let backoff = Backoff(initialDelay: .seconds(3), maximumDelay: .seconds(60), multiplier: multiplier)
            #expect(backoff.delay(afterFailures: 4, randomUnit: 0) == .seconds(3), "multiplier \(multiplier)")
        }
    }

    @Test func aJitterOrARandomNumberOutsideZeroToOneIsHeldToIt() {
        let wild = Backoff(initialDelay: .seconds(4), maximumDelay: .seconds(60), jitter: 7)
        #expect(wild.delay(afterFailures: 1, randomUnit: 0.5) == .seconds(2))
        #expect(wild.delay(afterFailures: 1, randomUnit: 2) == .zero)
        #expect(wild.delay(afterFailures: 1, randomUnit: -1) == .seconds(4))
        let none = Backoff(initialDelay: .seconds(4), maximumDelay: .seconds(60), jitter: -1)
        #expect(none.delay(afterFailures: 1, randomUnit: 1) == .seconds(4))
    }

    @Test func aJitterOrARandomNumberThatIsntFiniteCountsAsZero() {
        let unknown = Backoff(initialDelay: .seconds(4), maximumDelay: .seconds(60), jitter: .nan)
        #expect(unknown.delay(afterFailures: 1, randomUnit: 1) == .seconds(4))
        let half = Backoff(initialDelay: .seconds(4), maximumDelay: .seconds(60), jitter: 0.5)
        #expect(half.delay(afterFailures: 1, randomUnit: .infinity) == .seconds(4))
        #expect(half.delay(afterFailures: 1, randomUnit: .nan) == .seconds(4))
    }

    @Test(arguments: [Duration.zero, .seconds(-1)])
    func aFirstWaitOfNoTimeOrLessMeansNoWaitAtAll(initialDelay: Duration) {
        let backoff = Backoff(initialDelay: initialDelay, maximumDelay: .seconds(60))
        #expect(backoff.delay(afterFailures: 1, randomUnit: 0) == .zero)
        #expect(backoff.delay(afterFailures: 99, randomUnit: 0) == .zero)
    }

    @Test func aLongestWaitShorterThanTheFirstHoldsEveryWaitToIt() {
        let backoff = Backoff(initialDelay: .seconds(10), maximumDelay: .seconds(1), jitter: 0)
        #expect(backoff.delay(afterFailures: 1, randomUnit: 0) == .seconds(1))
        #expect(backoff.delay(afterFailures: 3, randomUnit: 0) == .seconds(1))
    }

    @Test func manyFailuresOrHugeGrowthStopAtTheLongestWait() {
        let backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(60))
        #expect(backoff.delay(afterFailures: 5_000, randomUnit: 0) == .seconds(60))
        #expect(backoff.delay(afterFailures: .max, randomUnit: 0) == .seconds(60))
        let fast = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(30), multiplier: 1e300)
        #expect(fast.delay(afterFailures: 2, randomUnit: 0) == .seconds(30))
    }

    @Test(arguments: [0, -4, .min])
    func noFailuresOrFewerWaitTheFirstWait(failures: Int) {
        let backoff = Backoff(initialDelay: .seconds(2), maximumDelay: .seconds(60))
        #expect(backoff.delay(afterFailures: failures, randomUnit: 0) == .seconds(2))
    }
}
