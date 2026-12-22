import Foundation
import NamusKitCoreTesting
import Testing

@Suite(.timeLimit(.minutes(1))) struct ImmediateClockTests {
    @Test func sleepsEndAtOnceMovingTheClockAndAreRecorded() async throws {
        let clock = ImmediateClock()
        try await clock.sleep(for: .seconds(2))
        try await clock.sleep(for: .milliseconds(500))
        #expect(clock.sleeps == [.seconds(2), .milliseconds(500)])
        #expect(clock.now == TestInstant(offset: .milliseconds(2_500)))
        #expect(clock.date == clock.startDate.addingTimeInterval(2.5))
    }

    @Test func aSleepWhoseDeadlineHasPassedRecordsNoWaitAndLeavesTheClock() async throws {
        let clock = ImmediateClock()
        clock.advance(by: .seconds(10))
        try await clock.sleep(until: TestInstant(offset: .seconds(4)))
        #expect(clock.sleeps == [.zero])
        #expect(clock.now == TestInstant(offset: .seconds(10)))
    }

    @Test func advancingMovesTheClockWithoutRecordingASleep() {
        let clock = ImmediateClock()
        clock.advance(by: .seconds(7))
        #expect(clock.sleeps.isEmpty)
        #expect(clock.now == TestInstant(offset: .seconds(7)))
    }

    @Test func aSleepInACancelledTaskThrowsAndIsNotRecorded() async {
        let clock = ImmediateClock()
        let sleep = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await clock.sleep(for: .seconds(1))
        }
        await #expect(throws: CancellationError.self) { try await sleep.value }
        #expect(clock.sleeps.isEmpty)
        #expect(clock.now == .start)
    }
}
