import Foundation
import Testing
@testable import NamusKitCore

struct DataWipeTests {
    let journal = InMemoryKeyValueStore()
    let ran = Recorder<String>()

    /// A step that records its ID when it runs.
    func step(_ id: String, phase: DataWipe.Phase = .erase) -> DataWipe.Step {
        DataWipe.Step(id, phase: phase) { [ran] in ran.record(id) }
    }

    /// A step that records its ID and then fails.
    func failingStep(_ id: String) -> DataWipe.Step {
        DataWipe.Step(id) { [ran] in
            ran.record(id)
            throw PlannedFailure(reason: id)
        }
    }

    // MARK: Running

    @Test func runsEveryStepAndClearsTheJournal() async {
        let wipe = DataWipe(steps: [step("messages"), step("files")], journal: journal)
        let report = await wipe.run()
        #expect(ran.values == ["messages", "files"])
        #expect(report.succeeded == ["messages", "files"])
        #expect(report.failures.isEmpty)
        #expect(report.isComplete)
        #expect(wipe.isPending == false)
    }

    @Test func runsPhaseByPhaseInTheGivenOrderWithinAPhase() async {
        let wipe = DataWipe(steps: [
            step("keys", phase: .finish),
            step("messages", phase: .erase),
            step("calls", phase: .stop),
            step("files", phase: .erase),
            step("log", phase: .finish),
            step("uploads", phase: .stop)
        ], journal: journal)
        let report = await wipe.run()
        #expect(ran.values == ["calls", "uploads", "messages", "files", "keys", "log"])
        #expect(report.succeeded == ran.values)
    }

    @Test func aStepIsInTheErasePhaseUnlessSaidOtherwise() {
        #expect(DataWipe.Step("messages") {}.phase == .erase)
    }

    @Test func phasesRunStopThenEraseThenFinish() {
        #expect(DataWipe.Phase.allCases == [.stop, .erase, .finish])
        #expect(DataWipe.Phase.stop < .erase)
        #expect(DataWipe.Phase.erase < .finish)
    }

    @Test func aWipeWithNoStepsIsComplete() async {
        let wipe = DataWipe(steps: [], journal: journal)
        let report = await wipe.run()
        #expect(report.isComplete)
        #expect(wipe.isPending == false)
    }

    // MARK: Failures

    @Test func aFailedStepDoesNotStopTheOthers() async throws {
        let wipe = DataWipe(steps: [step("messages"), failingStep("files"), step("keys")], journal: journal)
        let report = await wipe.run()
        #expect(ran.values == ["messages", "files", "keys"])
        #expect(report.succeeded == ["messages", "keys"])
        #expect(report.isComplete == false)
        let failure = try #require(report.failures.first)
        #expect(report.failures.count == 1)
        #expect(failure.step == "files")
        #expect(failure.error as? PlannedFailure == PlannedFailure(reason: "files"))
    }

    @Test func aFailedStepLeavesTheWipePendingAndARetryCanFinishIt() async {
        let attempts = Counter()
        let flaky = DataWipe.Step("files") {
            attempts.increment()
            if attempts.value == 1 {
                throw PlannedFailure()
            }
        }
        let wipe = DataWipe(steps: [flaky], journal: journal)
        #expect(await wipe.run().isComplete == false)
        #expect(wipe.isPending)
        #expect(await wipe.run().isComplete)
        #expect(wipe.isPending == false)
        #expect(attempts.value == 2)
    }

    // MARK: The journal

    @Test func theJournalIsNotedBeforeTheFirstStepRuns() async {
        let notedDuringStep = Recorder<Bool>()
        let journal = journal
        let wipe = DataWipe(steps: [DataWipe.Step("messages") {
            notedDuringStep.record(journal.data(for: "data-wipe.pending") != nil)
        }], journal: journal)
        #expect(wipe.isPending == false)
        _ = await wipe.run()
        #expect(notedDuringStep.values == [true])
    }

    @Test func theJournalKeyCanBeChosen() async {
        let notedDuringStep = Recorder<Bool>()
        let journal = journal
        let wipe = DataWipe(steps: [DataWipe.Step("messages") {
            notedDuringStep.record(journal.data(for: "wipe") != nil)
        }], journal: journal, journalKey: "wipe")
        _ = await wipe.run()
        #expect(notedDuringStep.values == [true])
        #expect(journal.data(for: "wipe") == nil)
    }

    @Test func aStepThatErasesTheJournalsStoreCannotLoseTheNote() async {
        let journal = journal
        let wipe = DataWipe(steps: [
            DataWipe.Step("settings") { journal.removeAll() },
            failingStep("files")
        ], journal: journal)
        _ = await wipe.run()
        #expect(wipe.isPending)
    }

    @Test func aWipeTheAppWasClosedDuringIsPendingAtTheNextLaunch() async {
        // The note a wipe left when the app was closed halfway through.
        journal.set(Data([1]), for: "data-wipe.pending")
        let wipe = DataWipe(steps: [step("messages")], journal: journal)
        #expect(wipe.isPending)
        #expect(await wipe.run().isComplete)
        #expect(wipe.isPending == false)
    }

    // MARK: Concurrency

    @Test func runningWhileAWipeIsUnderWayJoinsIt() async {
        let gate = Gate()
        let runs = Counter()
        let wipe = DataWipe(steps: [DataWipe.Step("held") {
            await gate.wait()
            runs.increment()
        }], journal: journal)
        // The step can't finish until the gate opens, so the first wipe is still under way for the second call.
        let first = await wipe.start()
        let second = await wipe.start()
        #expect(first == second)
        await gate.open()
        let report = await first.value
        #expect(report.succeeded == ["held"])
        #expect(runs.value == 1)
    }

    @Test func aWipeAfterAFinishedOneRunsTheStepsAgain() async {
        let wipe = DataWipe(steps: [step("messages")], journal: journal)
        _ = await wipe.run()
        _ = await wipe.run()
        #expect(ran.values == ["messages", "messages"])
    }

    @Test func cancellingTheCallerDoesNotCancelTheWipe() async {
        let sawCancellation = Recorder<Bool>()
        let wipe = DataWipe(steps: [DataWipe.Step("messages") {
            sawCancellation.record(Task.isCancelled)
        }], journal: journal)
        let caller = Task { await wipe.run() }
        caller.cancel()
        let report = await caller.value
        #expect(report.isComplete)
        #expect(sawCancellation.values == [false])
    }

    @Test func stepsFromARegistryRunInTheirPhases() async {
        var registry = Registry()
        registry.add(step("keys", phase: .finish))
        registry.add(step("messages"))
        registry.add(step("calls", phase: .stop))
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: journal)
        _ = await wipe.run()
        #expect(ran.values == ["calls", "messages", "keys"])
    }
}
