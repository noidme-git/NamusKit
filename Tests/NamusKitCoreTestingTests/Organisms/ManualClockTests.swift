import Foundation
import NamusKitCoreTesting
import Testing

@Suite(.timeLimit(.minutes(1))) struct ManualClockTests {
    @Test func aSleepEndsOnlyOnceTheClockReachesItsDeadline() async throws {
        let clock = ManualClock()
        let sleep = Task { try await clock.sleep(for: .seconds(5)) }
        await clock.waitForSleepers(count: 1)

        clock.advance(by: .seconds(4))
        #expect(clock.sleeperCount == 1)

        clock.advance(by: .seconds(1))
        #expect(clock.sleeperCount == 0)
        try await sleep.value
        #expect(clock.now == TestInstant(offset: .seconds(5)))
    }

    @Test func aSleepWhoseDeadlineHasPassedEndsAtOnce() async throws {
        let clock = ManualClock()
        clock.advance(by: .seconds(3))
        try await clock.sleep(until: TestInstant(offset: .seconds(1)))
        try await clock.sleep(until: clock.now)
        #expect(clock.sleeperCount == 0)
    }

    @Test func taskSleepUsesTheClock() async throws {
        let clock = ManualClock()
        let sleep = Task { try await Task.sleep(for: .milliseconds(250), clock: clock) }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .milliseconds(250))
        try await sleep.value
    }

    @Test func cancellingASleepingTaskEndsItsSleepWithCancellationError() async {
        let clock = ManualClock()
        let sleep = Task { try await clock.sleep(for: .seconds(60)) }
        await clock.waitForSleepers(count: 1)

        sleep.cancel()
        await #expect(throws: CancellationError.self) { try await sleep.value }
        #expect(clock.sleeperCount == 0)
    }

    @Test func aSleepInACancelledTaskThrowsWithoutWaiting() async {
        let clock = ManualClock()
        let sleep = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await clock.sleep(for: .seconds(60))
        }
        await #expect(throws: CancellationError.self) { try await sleep.value }
        #expect(clock.sleeperCount == 0)
    }

    @Test func advancingPartWayEndsOnlyTheSleepsItReaches() async throws {
        let clock = ManualClock()
        let short = Task { try await clock.sleep(for: .seconds(1)) }
        let long = Task { try await clock.sleep(for: .seconds(10)) }
        await clock.waitForSleepers(count: 2)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(1)))

        clock.advance(to: TestInstant(offset: .seconds(2)))
        try await short.value
        #expect(clock.sleeperCount == 1)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(10)))

        clock.advance(by: .seconds(8))
        try await long.value
        #expect(clock.nextDeadline == nil)
    }

    @Test func aSleepStartedAfterAMoveIsMeasuredFromTheNewTime() async throws {
        let clock = ManualClock()
        clock.advance(by: .seconds(30))
        let sleep = Task { try await clock.sleep(for: .seconds(5)) }
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(35)))
        clock.advance(by: .seconds(5))
        try await sleep.value
    }

    @Test func theDateFollowsTheClockFromItsStartDate() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let clock = ManualClock(startDate: start)
        #expect(clock.date == start)

        clock.advance(by: .milliseconds(1_500))
        #expect(clock.date == start.addingTimeInterval(1.5))

        clock.advance(by: .seconds(-1))
        #expect(clock.date == start.addingTimeInterval(0.5))
        #expect(clock.now == TestInstant(offset: .milliseconds(500)))
    }

    @Test func theDefaultStartDateIsAWholeSecond() {
        let date = ManualClock().date.timeIntervalSince1970
        #expect(date == date.rounded())
    }

    @Test func adjustingTheDateMovesNeitherTheClockNorItsSleeps() async throws {
        let clock = ManualClock()
        let start = clock.date
        let sleep = Task { try await clock.sleep(for: .seconds(1)) }
        await clock.waitForSleepers(count: 1)

        clock.adjustDate(by: .seconds(-3_600))
        #expect(clock.date == start.addingTimeInterval(-3_600))
        #expect(clock.now == .start)
        #expect(clock.sleeperCount == 1)

        clock.advance(by: .seconds(1))
        try await sleep.value
        #expect(clock.date == start.addingTimeInterval(-3_599))
    }

    @Test func waitingForSleepersReturnsAtOnceWhenEnoughAreAlreadyWaiting() async {
        let clock = ManualClock()
        await clock.waitForSleepers(count: 0)
        let sleep = Task { try await clock.sleep(for: .seconds(1)) }
        await clock.waitForSleepers(count: 1)
        await clock.waitForSleepers(count: 1)
        sleep.cancel()
    }

    @Test func sleepsThatShareADeadlineAllEndWhenTheClockReachesIt() async throws {
        let clock = ManualClock()
        let first = Task { try await clock.sleep(for: .seconds(2)) }
        let second = Task { try await clock.sleep(for: .seconds(2)) }
        await clock.waitForSleepers(count: 2)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(2)))

        clock.advance(to: TestInstant(offset: .seconds(2)))

        try await first.value
        try await second.value
        #expect(clock.sleeperCount == 0)
        #expect(clock.nextDeadline == nil)
    }

    @Test func waitingForSleepersEndsWhenTheWaitingTaskIsCancelled() async {
        let clock = ManualClock()
        let wait = Task { await clock.waitForSleepers(count: 1) }
        wait.cancel()
        await wait.value
        #expect(clock.sleeperCount == 0)
    }

    @Test func everySleepThatHadToWaitIsCountedTheEndedOnesToo() async throws {
        let clock = ManualClock()
        try await clock.sleep(for: .zero)
        #expect(clock.startedSleepCount == 0)

        let first = Task { try await clock.sleep(for: .seconds(1)) }
        await clock.waitForStartedSleeps(count: 1)
        clock.advance(by: .seconds(1))
        try await first.value
        #expect(clock.sleeperCount == 0)
        #expect(clock.startedSleepCount == 1)
    }

    @Test func waitingForStartedSleepsSeesANewSleepThatLooksLikeOneThatEnded() async throws {
        let clock = ManualClock()
        let first = Task { try await clock.sleep(for: .seconds(1)) }
        await clock.waitForStartedSleeps(count: 1)
        let second = Task {
            try await first.value
            try await clock.sleep(for: .seconds(1))
        }
        clock.advance(by: .seconds(1))
        // One sleep waits before and after: only the count of those started tells the second has begun.
        await clock.waitForStartedSleeps(count: 2)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(2)))
        clock.advance(by: .seconds(1))
        try await second.value
    }

    @Test func waitingForStartedSleepsEndsWhenTheWaitingTaskIsCancelled() async {
        let clock = ManualClock()
        let wait = Task { await clock.waitForStartedSleeps(count: 1) }
        wait.cancel()
        await wait.value
        #expect(clock.startedSleepCount == 0)
    }

    @Test func theTimeEachWaitingSleepHasLeftComesShortestFirst() async throws {
        let clock = ManualClock()
        #expect(clock.pendingWaits == [])
        let long = Task { try await clock.sleep(for: .seconds(10)) }
        let short = Task { try await clock.sleep(for: .seconds(3)) }
        await clock.waitForSleepers(count: 2)
        #expect(clock.pendingWaits == [.seconds(3), .seconds(10)])

        clock.advance(by: .seconds(3))
        try await short.value
        #expect(clock.pendingWaits == [.seconds(7)])
        long.cancel()
    }
}

@Suite struct TestInstantTests {
    @Test func instantsMeasureDurationsBetweenThem() {
        let early = TestInstant(offset: .seconds(2))
        let late = early.advanced(by: .seconds(3))
        #expect(late.offset == .seconds(5))
        #expect(early.duration(to: late) == .seconds(3))
        #expect(late.duration(to: early) == .seconds(-3))
        #expect(early < late)
        #expect(TestInstant.start.offset == .zero)
    }

    @Test func anInstantDescribesItsOffsetFromTheStart() {
        #expect(TestInstant(offset: .seconds(2)).description == "+2.0 seconds")
        #expect(TestInstant(offset: .seconds(-2)).description == "-2.0 seconds")
    }
}
