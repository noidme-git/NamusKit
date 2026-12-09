import Testing
import NamusKitCore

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
        var sleeps = clock.sleeps.makeAsyncIterator()
        let sleeping = Task { try await stopwatch.sleep(until: .seconds(5)) }
        let deadline = await sleeps.next()
        // Five seconds after the stopwatch started, which was ten seconds after the clock did.
        #expect(deadline?.offset == .seconds(15))
        clock.advance(by: .seconds(4))
        #expect(clock.waitingSleepCount == 1)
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
        #expect(clock.waitingSleepCount == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func sleepingForADurationCountsFromThePresentReading() async throws {
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        clock.advance(by: .seconds(3))
        var sleeps = clock.sleeps.makeAsyncIterator()
        let sleeping = Task { try await stopwatch.sleep(for: .seconds(2)) }
        let deadline = await sleeps.next()
        #expect(deadline?.offset == .seconds(5))
        clock.advance(by: .seconds(2))
        try await sleeping.value
        #expect(stopwatch.elapsed == .seconds(5))
    }

    @Test(.timeLimit(.minutes(1)))
    func cancellingTheWaitingTaskEndsItsSleepWithCancellationError() async {
        let clock = ManualClock()
        let stopwatch = Stopwatch(clock)
        var sleeps = clock.sleeps.makeAsyncIterator()
        let sleeping = Task { try await stopwatch.sleep(for: .seconds(60)) }
        _ = await sleeps.next()
        sleeping.cancel()
        await #expect(throws: CancellationError.self) {
            try await sleeping.value
        }
        #expect(clock.waitingSleepCount == 0)
    }
}
