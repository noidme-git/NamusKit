import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitCore

/// Resuming a pending wipe, and calls that come while a wipe runs.
@Suite(.timeLimit(.minutes(1)))
struct DataWipeResumingTests: DataWipeTesting {
    let journal = InMemoryKeyValueStore()
    let ran = Recorder<String>()

    // MARK: Resuming

    /// An app erased while offline: the server doesn't answer in time, the person sets the app up again and saves
    /// something new, and at the next launch only the server's step runs again.
    @Test(.timeLimit(.minutes(1)))
    func resumingRunsOnlyTheUnfinishedStepsSoWhatWasSavedSinceStays() async throws {
        let clock = ManualClock()
        let files = InMemoryFileStore()
        let offline = Gate()
        let attempts = Counter()
        let wipe = DataWipe(steps: [
            DataWipe.Step("files") { files.removeAll() },
            DataWipe.Step("server copies", timeLimit: .seconds(4)) {
                if attempts.incremented() == 1 {
                    await offline.wait()
                }
            },
            DataWipe.Step("keys", phase: .finish) {}
        ], journal: journal, clock: clock)
        try files.save(Data("before".utf8), to: "before.txt")
        let erasing = Task { await wipe.run() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        let first = await erasing.value
        #expect(first.succeeded == ["files", "keys"])
        #expect(first.failures.map(\.stepID) == ["server copies"])
        #expect(try files.load("before.txt") == nil)
        #expect(wipe.isPending)

        try files.save(Data("after".utf8), to: "after.txt")
        let second = await wipe.resume()
        #expect(second.succeeded == ["server copies"])
        #expect(second.isComplete)
        #expect(wipe.isPending == false)
        #expect(try files.load("after.txt") == Data("after".utf8))
        await offline.open()
    }

    @Test(.timeLimit(.minutes(1)))
    func aWipeTheAppWasClosedDuringResumesWithTheStepsItHadNotFinished() async {
        let filesStarted = Gate()
        let closed = Gate()
        let wipe = DataWipe(steps: [
            step("messages"),
            DataWipe.Step("files") {
                await filesStarted.open()
                // The app is closed while this step runs, so it never returns.
                await closed.wait()
            },
            step("keys", phase: .finish)
        ], journal: journal)
        let interrupted = Task { await wipe.run() }
        await filesStarted.wait()

        // The next launch: a new wipe over the same journal.
        let resumed = Recorder<String>()
        let nextLaunch = DataWipe(steps: [
            DataWipe.Step("messages") { resumed.record("messages") },
            DataWipe.Step("files") { resumed.record("files") },
            DataWipe.Step("keys", phase: .finish) { resumed.record("keys") }
        ], journal: journal)
        #expect(nextLaunch.isPending)
        #expect(await nextLaunch.resume().isComplete)
        #expect(resumed.values == ["files", "keys"])
        #expect(nextLaunch.isPending == false)
        await closed.open()
        _ = await interrupted.value
    }

    /// The server didn't answer the withdraw step, so nothing was erased; at the next launch, a new wipe over the same
    /// journal asks the server again before it erases.
    @Test func aWipeHeldBackByAFailedWithdrawalStartsThereAgainAfterARelaunch() async {
        let earlier = DataWipe(steps: [
            step("server posts", phase: .withdraw),
            failingStep("server account", phase: .withdraw),
            step("messages"),
            step("keys", phase: .finish)
        ], journal: journal)
        _ = await earlier.run()
        #expect(ran.values == ["server posts", "server account"])

        let resumed = Recorder<String>()
        let nextLaunch = DataWipe(steps: [
            DataWipe.Step("server posts", phase: .withdraw) { resumed.record("server posts") },
            DataWipe.Step("server account", phase: .withdraw) { resumed.record("server account") },
            DataWipe.Step("messages") { resumed.record("messages") },
            DataWipe.Step("keys", phase: .finish) { resumed.record("keys") }
        ], journal: journal)
        #expect(nextLaunch.isPending)
        #expect(await nextLaunch.resume().isComplete)
        #expect(resumed.values == ["server account", "messages", "keys"])
        #expect(nextLaunch.isPending == false)
    }

    @Test func resumingWhenNoWipeIsPendingDoesNothing() async {
        let wipe = DataWipe(steps: [step("messages")], journal: journal)
        let report = await wipe.resume()
        #expect(report.isComplete)
        #expect(report.succeeded.isEmpty)
        #expect(ran.values.isEmpty)
        #expect(wipe.isPending == false)
    }

    @Test func aNoteThatDoesNotListItsStepsResumesEveryStep() async {
        // The note an older version of the wipe left: a flag, with no steps listed.
        journal.save(Data([1]), to: "data-wipe.pending")
        let wipe = DataWipe(steps: [step("messages"), step("files")], journal: journal)
        #expect(wipe.isPending)
        #expect(await wipe.resume().succeeded == ["messages", "files"])
        #expect(wipe.isPending == false)
    }

    @Test func stepsTheWipeNoLongerHasAreDroppedFromTheNote() async {
        // "uploads" failed in a version of the app that had it; this version doesn't.
        let earlier = DataWipe(steps: [step("messages"), failingStep("uploads")], journal: journal)
        _ = await earlier.run()
        let wipe = DataWipe(steps: [step("messages")], journal: journal)
        #expect(wipe.isPending)
        let report = await wipe.resume()
        #expect(report.isComplete)
        #expect(report.succeeded.isEmpty)
        #expect(wipe.isPending == false)
    }

    @Test func runningWhileAWipeIsPendingRunsEveryStep() async {
        // The person asks to erase everything again: what was saved since the failed wipe goes too.
        let wipe = DataWipe(steps: [step("messages"), failingStep("files")], journal: journal)
        _ = await wipe.run()
        #expect(wipe.isPending)
        _ = await wipe.run()
        #expect(ran.values == ["messages", "files", "messages", "files"])
    }

    // MARK: Concurrency

    @Test func runningWhileAWipeIsUnderWayJoinsIt() async {
        let gate = Gate()
        let runs = Counter()
        let wipe = DataWipe(steps: [DataWipe.Step("held") {
            await gate.wait()
            runs.increment()
        }], journal: journal)
        // The step can't finish until the gate opens, so the first wipe is still under way for the later calls.
        let first = await wipe.start(everyStep: true)
        let second = await wipe.start(everyStep: true)
        let resumed = await wipe.start(everyStep: false)
        #expect(first == second)
        #expect(first == resumed)
        await gate.open()
        let report = await first.value
        #expect(report.succeeded == ["held"])
        #expect(runs.value == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func runningWhileAResumedWipeIsUnderWayRunsEveryStepOnceItEnds() async {
        let held = Gate()
        let resuming = Gate()
        let attempts = Counter()
        let wipe = DataWipe(steps: [
            step("messages"),
            DataWipe.Step("files") { [ran] in
                ran.record("files")
                switch attempts.incremented() {
                case 1:
                    throw PlannedFailure()
                case 2:
                    await resuming.open()
                    await held.wait()
                default:
                    break
                }
            }
        ], journal: journal)
        _ = await wipe.run()
        let resumed = await wipe.start(everyStep: false)
        await resuming.wait()
        let everything = await wipe.start(everyStep: true)
        #expect(everything != resumed)
        await held.open()
        #expect(await resumed.value.succeeded == ["files"])
        #expect(await everything.value.succeeded == ["messages", "files"])
        #expect(ran.values == ["messages", "files", "files", "messages", "files"])
        #expect(wipe.isPending == false)
    }

    @Test func aWipeAfterAFinishedOneRunsTheStepsAgain() async {
        let wipe = DataWipe(steps: [step("messages")], journal: journal)
        _ = await wipe.run()
        _ = await wipe.run()
        #expect(ran.values == ["messages", "messages"])
    }

    @Test(.timeLimit(.minutes(1)), arguments: [nil, Duration.seconds(10)])
    func cancellingTheCallerDoesNotCancelTheWipe(timeLimit: Duration?) async {
        let started = Gate()
        let held = Gate()
        let sawCancellation = Recorder<Bool>()
        // A clock that never moves, so a step with a time limit can't run out of it.
        let wipe = DataWipe(steps: [DataWipe.Step("messages", timeLimit: timeLimit) {
            await started.open()
            await held.wait()
            sawCancellation.record(Task.isCancelled)
        }], journal: journal, clock: ManualClock())
        let caller = Task { await wipe.run() }
        await started.wait()
        caller.cancel()
        await held.open()
        let report = await caller.value
        #expect(report.isComplete)
        #expect(sawCancellation.values == [false])
    }
}
