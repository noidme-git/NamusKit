import Foundation
import Testing
@testable import NamusKitCore

struct DataWipeTimeLimitTests: DataWipeTesting {
    let journal = InMemoryKeyValueStore()
    let ran = Recorder<String>()

    @Test(.timeLimit(.minutes(1)))
    func aStepThatRunsPastItsTimeLimitIsGivenUpOnAndTheOthersStillRun() async throws {
        let clock = ManualClock()
        let held = Gate()
        // A step that never finishes on its own, like a part of the app that doesn't answer.
        let wipe = DataWipe(steps: [
            DataWipe.Step("calls", phase: .stop, timeLimit: .seconds(2)) { await held.wait() },
            step("keys", phase: .finish)
        ], journal: journal, clock: clock)
        let running = Task { await wipe.run() }
        var sleeps = clock.sleeps.makeAsyncIterator()
        let deadline = await sleeps.next()
        #expect(deadline?.offset == .seconds(2))
        clock.advance(by: .seconds(2))
        let report = await running.value
        #expect(report.succeeded == ["keys"])
        let failure = try #require(report.failures.first)
        #expect(report.failures.count == 1)
        #expect(failure.stepID == "calls")
        #expect(failure.error as? CoreError == .timedOut)
        #expect(wipe.isPending)
        await held.open()
    }

    @Test(.timeLimit(.minutes(1)))
    func aStepThatRunsPastItsTimeLimitIsCancelledAndLeftBehind() async {
        let clock = ManualClock()
        let held = Gate()
        let stopped = Gate()
        let sawCancellation = Recorder<Bool>()
        let wipe = DataWipe(steps: [DataWipe.Step("calls", timeLimit: .seconds(2)) {
            await held.wait()
            sawCancellation.record(Task.isCancelled)
            await stopped.open()
        }], journal: journal, clock: clock)
        let running = Task { await wipe.run() }
        var sleeps = clock.sleeps.makeAsyncIterator()
        _ = await sleeps.next()
        clock.advance(by: .seconds(2))
        // The wipe reports without waiting for the step, which is still held.
        #expect(await running.value.isComplete == false)
        #expect(sawCancellation.values.isEmpty)
        await held.open()
        await stopped.wait()
        #expect(sawCancellation.values == [true])
    }

    @Test(.timeLimit(.minutes(1)))
    func aStepsTimeLimitCountsFromWhenTheWipeStartsIt() async {
        // The step moves the clock on as soon as it starts, as other work does while a timer waits for a thread. A
        // limit counted from when the timer's task first runs would end a second late, on some runs; so it runs often.
        for _ in 0..<50 {
            let clock = ManualClock()
            let held = Gate()
            let wipe = DataWipe(steps: [DataWipe.Step("calls", timeLimit: .seconds(2)) {
                clock.advance(by: .seconds(1))
                await held.wait()
            }], journal: InMemoryKeyValueStore(), clock: clock)
            let running = Task { await wipe.run() }
            var sleeps = clock.sleeps.makeAsyncIterator()
            let deadline = await sleeps.next()
            #expect(deadline?.offset == .seconds(2))
            clock.advance(by: .seconds(2))
            #expect(await running.value.failures.first?.error as? CoreError == .timedOut)
            await held.open()
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func eachStepHasItsOwnTimeLimit() async {
        let clock = ManualClock()
        let first = Gate()
        let second = Gate()
        let wipe = DataWipe(steps: [
            DataWipe.Step("calls", timeLimit: .seconds(4)) { await first.wait() },
            DataWipe.Step("uploads", timeLimit: .seconds(30)) { await second.wait() }
        ], journal: journal, clock: clock)
        let running = Task { await wipe.run() }
        var sleeps = clock.sleeps.makeAsyncIterator()
        let firstDeadline = await sleeps.next()
        await first.open()
        let secondDeadline = await sleeps.next()
        await second.open()
        #expect(firstDeadline?.offset == .seconds(4))
        #expect(secondDeadline?.offset == .seconds(30))
        #expect(await running.value.isComplete)
    }

    @Test(.timeLimit(.minutes(1)))
    func aStepWithoutATimeLimitRunsUntilItReturns() async {
        let clock = ManualClock()
        let started = Gate()
        let held = Gate()
        let wipe = DataWipe(steps: [DataWipe.Step("files") {
            await started.open()
            await held.wait()
        }], journal: journal, clock: clock)
        let running = Task { await wipe.run() }
        await started.wait()
        clock.advance(by: .seconds(3_600))
        #expect(clock.waitingSleepCount == 0)
        await held.open()
        #expect(await running.value.isComplete)
    }

    @Test func aStepThatFinishesInTimeStopsItsTimer() async {
        let clock = ManualClock()
        let wipe = DataWipe(steps: [
            DataWipe.Step("calls", timeLimit: .seconds(2)) {},
            DataWipe.Step("uploads", timeLimit: .seconds(2)) { throw PlannedFailure() }
        ], journal: journal, clock: clock)
        _ = await wipe.run()
        #expect(clock.waitingSleepCount == 0)
    }
}
