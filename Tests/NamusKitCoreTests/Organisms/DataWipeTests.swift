import Foundation
import Testing
@testable import NamusKitCore

/// What the data wipe's tests share: a journal, and steps that record when they run.
protocol DataWipeTesting {
    var journal: InMemoryKeyValueStore { get }
    var ran: Recorder<String> { get }
}

extension DataWipeTesting {
    /// A step that records its ID when it runs.
    func step(_ id: String, phase: DataWipe.Phase = .erase) -> DataWipe.Step {
        DataWipe.Step(id, phase: phase) { [ran] in ran.record(id) }
    }

    /// A step that records its ID and then fails.
    func failingStep(_ id: String, phase: DataWipe.Phase = .erase) -> DataWipe.Step {
        DataWipe.Step(id, phase: phase) { [ran] in
            ran.record(id)
            throw PlannedFailure(reason: id)
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
struct DataWipeTests: DataWipeTesting {
    let journal = InMemoryKeyValueStore()
    let ran = Recorder<String>()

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
            step("server posts", phase: .withdraw),
            step("files", phase: .erase),
            step("log", phase: .finish),
            step("uploads", phase: .stop),
            step("server account", phase: .withdraw)
        ], journal: journal)
        let report = await wipe.run()
        #expect(ran.values == [
            "server posts", "server account", "calls", "uploads", "messages", "files", "keys", "log"
        ])
        #expect(report.succeeded == ran.values)
    }

    @Test func aStepIsInTheErasePhaseWithNoTimeLimitUnlessSaidOtherwise() {
        let step = DataWipe.Step("messages") {}
        #expect(step.phase == .erase)
        #expect(step.timeLimit == nil)
    }

    @Test func phasesRunWithdrawThenStopThenEraseThenFinish() {
        #expect(DataWipe.Phase.allCases == [.withdraw, .stop, .erase, .finish])
        #expect(DataWipe.Phase.withdraw < .stop)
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
        #expect(failure.stepID == "files")
        #expect(failure.error as? PlannedFailure == PlannedFailure(reason: "files"))
    }

    @Test func aFailedStepLeavesTheWipePendingAndResumingRunsItAlone() async {
        let attempts = Counter()
        let flaky = DataWipe.Step("files") { [ran] in
            ran.record("files")
            if attempts.incremented() == 1 {
                throw PlannedFailure()
            }
        }
        let wipe = DataWipe(steps: [step("messages"), flaky, step("keys", phase: .finish)], journal: journal)
        #expect(await wipe.run().isComplete == false)
        #expect(wipe.isPending)
        let report = await wipe.resume()
        #expect(report.succeeded == ["files"])
        #expect(report.isComplete)
        #expect(wipe.isPending == false)
        #expect(ran.values == ["messages", "files", "keys", "files"])
    }

    // MARK: The journal

    @Test func theJournalIsNotedBeforeTheFirstStepRuns() async {
        let notedDuringStep = Recorder<Bool>()
        let journal = journal
        let wipe = DataWipe(steps: [DataWipe.Step("messages") {
            notedDuringStep.record(journal.load("data-wipe.pending") != nil)
        }], journal: journal)
        #expect(wipe.isPending == false)
        _ = await wipe.run()
        #expect(notedDuringStep.values == [true])
    }

    @Test func theJournalKeyCanBeChosen() async {
        let notedDuringStep = Recorder<Bool>()
        let journal = journal
        let wipe = DataWipe(steps: [DataWipe.Step("messages") {
            notedDuringStep.record(journal.load("wipe") != nil)
        }], journal: journal, journalKey: "wipe")
        _ = await wipe.run()
        #expect(notedDuringStep.values == [true])
        #expect(journal.load("wipe") == nil)
    }

    @Test func aStepThatErasesTheJournalsStoreCannotLoseTheNote() async {
        let journal = journal
        let wipe = DataWipe(steps: [
            DataWipe.Step("settings") { journal.removeAll() },
            failingStep("files")
        ], journal: journal)
        _ = await wipe.run()
        #expect(wipe.isPending)
        #expect(await wipe.resume().succeeded == [])
        #expect(ran.values == ["files", "files"])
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

    // MARK: Steps that share an ID

    @Test func twoStepsAddedUnderOneIDBothRun() async {
        // Two stores of one kit, each adding its step under the ID the kit gives it: both stores must be erased.
        var registry = Registry()
        registry.add(DataWipe.Step("mutes") { [ran] in ran.record("first store") })
        registry.add(DataWipe.Step("mutes") { [ran] in ran.record("second store") })
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: journal)
        let report = await wipe.run()
        #expect(ran.values == ["first store", "second store"])
        #expect(report.succeeded == ["mutes", "mutes"])
        #expect(wipe.isPending == false)
    }

    @Test func whileOneOfTwoStepsUnderOneIDHasntFinishedAResumeRunsBoth() async {
        var registry = Registry()
        registry.add(DataWipe.Step("mutes") { [ran] in ran.record("first store") })
        registry.add(DataWipe.Step("mutes") { [ran] in
            ran.record("second store")
            throw PlannedFailure(reason: "second store")
        })
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: journal)
        let report = await wipe.run()
        #expect(report.succeeded == ["mutes"])
        #expect(report.failures.map(\.stepID) == ["mutes"])
        #expect(wipe.isPending)
        _ = await wipe.resume()
        #expect(ran.values == ["first store", "second store", "first store", "second store"])
    }
}
