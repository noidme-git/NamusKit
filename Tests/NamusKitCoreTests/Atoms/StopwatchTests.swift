import Testing
import NamusKitCore
import NamusKitCoreTesting

struct StopwatchTests {
    @Test func itReadsTheTimeSinceItStartedNotSinceTheClockDid() {
        let clock = ManualClock()
        clock.advance(by: .seconds(5))
        let stopwatch = Stopwatch(clock)
        #expect(stopwatch.elapsed == .zero)
        clock.advance(by: .milliseconds(1_500))
        #expect(stopwatch.elapsed == .milliseconds(1_500))
    }

    @Test func aCopyReadsTheSameTime() {
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        clock.advance(by: .seconds(2))
        let copy = stopwatch
        clock.advance(by: .seconds(1))
        #expect(copy.elapsed == .seconds(3))
        #expect(stopwatch.elapsed == .seconds(3))
    }

    @Test(.timeLimit(.minutes(1)))
    func sleepingUntilAReadingWaitsForTheClockToReachIt() async throws {
        let clock = ManualClock()
        clock.advance(by: .seconds(10))
        let stopwatch = Stopwatch(clock)
        let sleeping = Task { try await stopwatch.sleep(until: .seconds(5)) }
        await clock.waitForSleepers(count: 1)
        // Five seconds after the stopwatch started, which was ten seconds after the clock did.
        #expect(clock.nextDeadline?.offset == .seconds(15))
        clock.advance(by: .seconds(4))
        #expect(clock.sleeperCount == 1)
        clock.advance(by: .seconds(1))
        try await sleeping.value
        #expect(stopwatch.elapsed == .seconds(5))
    }

    @Test(.timeLimit(.minutes(1)))
    func sleepingUntilAReadingAlreadyPassedEndsAtOnce() async throws {
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        clock.advance(by: .seconds(3))
        try await stopwatch.sleep(until: .seconds(2))
        try await stopwatch.sleep(until: .seconds(3))
        #expect(clock.sleeperCount == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func sleepingForADurationCountsFromThePresentReading() async throws {
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        clock.advance(by: .seconds(3))
        let sleeping = Task { try await stopwatch.sleep(for: .seconds(2)) }
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline?.offset == .seconds(5))
        clock.advance(by: .seconds(2))
        try await sleeping.value
        #expect(stopwatch.elapsed == .seconds(5))
    }

    @Test(.timeLimit(.minutes(1)))
    func cancellingTheWaitingTaskEndsItsSleepWithCancellationError() async {
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        let sleeping = Task { try await stopwatch.sleep(for: .seconds(60)) }
        await clock.waitForSleepers(count: 1)
        sleeping.cancel()
        await #expect(throws: CancellationError.self) {
            try await sleeping.value
        }
        #expect(clock.sleeperCount == 0)
    }
}
