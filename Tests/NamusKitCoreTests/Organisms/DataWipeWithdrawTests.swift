import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitCore

/// The withdraw phase: steps that ask servers to delete what the app put there, while the keys and the network still
/// work, and what a wipe does when one of them fails.
@Suite(.timeLimit(.minutes(1)))
struct DataWipeWithdrawTests: DataWipeTesting {
    let journal = InMemoryKeyValueStore()
    let ran = Recorder<String>()

    /// The steps of an app that keeps posts and an account on a server: two withdraw steps, the second as given, and
    /// one step in each later phase.
    func steps(withdrawingAccount account: DataWipe.Step) -> [DataWipe.Step] {
        [
            step("keys", phase: .finish),
            step("messages"),
            step("calls", phase: .stop),
            step("server posts", phase: .withdraw),
            account
        ]
    }

    /// A withdraw step that records its ID, and fails the first `failures` times it runs.
    func flakyWithdrawal(_ id: String, failures: Int) -> DataWipe.Step {
        let attempts = Counter()
        return DataWipe.Step(id, phase: .withdraw) { [ran] in
            ran.record(id)
            if attempts.incremented() <= failures {
                throw PlannedFailure(reason: id)
            }
        }
    }

    // MARK: Withdrawals that must succeed

    @Test func aFailedWithdrawStepErasesNothingAndLeavesTheWipePending() async throws {
        let wipe = DataWipe(
            steps: steps(withdrawingAccount: failingStep("server account", phase: .withdraw)),
            journal: journal
        )
        let report = await wipe.run()
        // Every withdraw step runs, and nothing after them.
        #expect(ran.values == ["server posts", "server account"])
        #expect(report.succeeded == ["server posts"])
        let failure = try #require(report.failures.first)
        #expect(report.failures.count == 1)
        #expect(failure.stepID == "server account")
        #expect(failure.phase == .withdraw)
        #expect(failure.error as? PlannedFailure == PlannedFailure(reason: "server account"))
        #expect(report.skippedWithdrawals.isEmpty)
        #expect(report.isComplete == false)
        #expect(wipe.isPending)
    }

    @Test func withdrawalsMustSucceedUnlessTheWipeIsToldOtherwise() async {
        let wipe = DataWipe(
            steps: steps(withdrawingAccount: failingStep("server account", phase: .withdraw)),
            journal: journal
        )
        let byDefault = await wipe.run()
        let mustSucceed = await wipe.run(withdrawing: .mustSucceed)
        #expect(byDefault.succeeded == ["server posts"])
        #expect(mustSucceed.succeeded == ["server posts"])
        #expect(ran.values == ["server posts", "server account", "server posts", "server account"])
    }

    @Test func resumingStartsAgainAtTheWithdrawStepsThatFailedThenErases() async {
        let wipe = DataWipe(
            steps: steps(withdrawingAccount: flakyWithdrawal("server account", failures: 1)),
            journal: journal
        )
        _ = await wipe.run()
        let report = await wipe.resume()
        #expect(report.succeeded == ["server account", "calls", "messages", "keys"])
        #expect(report.isComplete)
        #expect(wipe.isPending == false)
        #expect(ran.values == ["server posts", "server account", "server account", "calls", "messages", "keys"])
    }

    @Test func aWithdrawStepThatKeepsFailingKeepsEveryResumeFromErasing() async {
        let wipe = DataWipe(
            steps: steps(withdrawingAccount: failingStep("server account", phase: .withdraw)),
            journal: journal
        )
        _ = await wipe.run()
        let report = await wipe.resume()
        #expect(report.succeeded.isEmpty)
        #expect(report.failures.map(\.stepID) == ["server account"])
        #expect(wipe.isPending)
        #expect(ran.values == ["server posts", "server account", "server account"])
    }

    // MARK: Erasing anyway

    @Test func erasingAnywayNamesTheFailedWithdrawStepsAndErasesEverything() async {
        let wipe = DataWipe(
            steps: steps(withdrawingAccount: failingStep("server account", phase: .withdraw)),
            journal: journal
        )
        let report = await wipe.run(withdrawing: .skipFailed)
        #expect(ran.values == ["server posts", "server account", "calls", "messages", "keys"])
        #expect(report.succeeded == ["server posts", "calls", "messages", "keys"])
        #expect(report.skippedWithdrawals == ["server account"])
        #expect(report.failures.isEmpty)
        #expect(report.isComplete)
        #expect(wipe.isPending == false)
    }

    @Test func erasingAnywaySkipsOnlyWithdrawStepsAndResumingRunsTheOtherFailuresAlone() async {
        let wipe = DataWipe(steps: [
            failingStep("server account", phase: .withdraw),
            failingStep("messages"),
            step("keys", phase: .finish)
        ], journal: journal)
        let report = await wipe.run(withdrawing: .skipFailed)
        #expect(report.skippedWithdrawals == ["server account"])
        #expect(report.failures.map(\.stepID) == ["messages"])
        #expect(report.failures.map(\.phase) == [.erase])
        #expect(wipe.isPending)
        _ = await wipe.resume()
        #expect(ran.values == ["server account", "messages", "keys", "messages"])
    }

    // MARK: Time limits

    @Test(.timeLimit(.minutes(1)))
    func aWithdrawStepPastItsTimeLimitHoldsBackErasingWhenWithdrawalsMustSucceed() async throws {
        let clock = ManualClock()
        let offline = Gate()
        let account = DataWipe.Step("server account", phase: .withdraw, timeLimit: .seconds(30)) {
            await offline.wait()
        }
        let wipe = DataWipe(steps: steps(withdrawingAccount: account), journal: journal, clock: clock)
        let running = Task { await wipe.run(withdrawing: .mustSucceed) }
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline?.offset == .seconds(30))
        clock.advance(by: .seconds(30))
        let report = await running.value
        let failure = try #require(report.failures.first)
        #expect(failure.stepID == "server account")
        #expect(failure.error as? CoreError == .timedOut)
        #expect(report.succeeded == ["server posts"])
        #expect(ran.values == ["server posts"])
        #expect(wipe.isPending)
        await offline.open()
    }

    @Test(.timeLimit(.minutes(1)))
    func aWithdrawStepPastItsTimeLimitIsSkippedWhenErasingAnyway() async {
        let clock = ManualClock()
        let offline = Gate()
        let account = DataWipe.Step("server account", phase: .withdraw, timeLimit: .seconds(30)) {
            await offline.wait()
        }
        let wipe = DataWipe(steps: steps(withdrawingAccount: account), journal: journal, clock: clock)
        let running = Task { await wipe.run(withdrawing: .skipFailed) }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(30))
        let report = await running.value
        #expect(report.skippedWithdrawals == ["server account"])
        #expect(report.succeeded == ["server posts", "calls", "messages", "keys"])
        #expect(report.isComplete)
        #expect(wipe.isPending == false)
        await offline.open()
    }

    // MARK: Calls while a wipe runs

    @Test(.timeLimit(.minutes(1)))
    func erasingAnywayWhileAWipeWaitsOnAWithdrawalRunsOnceItEnds() async {
        // The person chooses to erase anyway while the first wipe still waits on the server: their choice isn't lost.
        let started = Gate()
        let offline = Gate()
        let attempts = Counter()
        let wipe = DataWipe(steps: steps(withdrawingAccount: DataWipe.Step("server account", phase: .withdraw) {
            if attempts.incremented() == 1 {
                await started.open()
                await offline.wait()
                throw PlannedFailure()
            }
            throw PlannedFailure()
        }), journal: journal)
        let first = await wipe.start(everyStep: true)
        await started.wait()
        let anyway = await wipe.start(everyStep: true, withdrawing: .skipFailed)
        #expect(anyway != first)
        await offline.open()
        #expect(await first.value.succeeded == ["server posts"])
        let report = await anyway.value
        #expect(report.skippedWithdrawals == ["server account"])
        #expect(report.succeeded == ["server posts", "calls", "messages", "keys"])
        #expect(wipe.isPending == false)
    }

    @Test(.timeLimit(.minutes(1)))
    func aWipeAskedForWhileOneErasesAnywayJoinsIt() async {
        let started = Gate()
        let held = Gate()
        let wipe = DataWipe(steps: steps(withdrawingAccount: DataWipe.Step("server account", phase: .withdraw) {
            await started.open()
            await held.wait()
            throw PlannedFailure()
        }), journal: journal)
        let anyway = await wipe.start(everyStep: true, withdrawing: .skipFailed)
        await started.wait()
        let mustSucceed = await wipe.start(everyStep: true, withdrawing: .mustSucceed)
        let resumed = await wipe.start(everyStep: false)
        #expect(mustSucceed == anyway)
        #expect(resumed == anyway)
        await held.open()
        #expect(await anyway.value.skippedWithdrawals == ["server account"])
        #expect(ran.values == ["server posts", "calls", "messages", "keys"])
    }
}

// MARK: - The log

extension LogCoverageTests {
    @Test func aWipeLogsHoldingBackForAFailedWithdrawalAndSkippingOne() async {
        let journal = InMemoryKeyValueStore()
        let steps = [
            DataWipe.Step("alice-posts", phase: .withdraw) { throw PlannedFailure(reason: "alice's posts") },
            DataWipe.Step("alice-messages") {}
        ]
        let wipe = DataWipe(steps: steps, journal: journal, log: log)
        _ = await wipe.run()
        _ = await wipe.run(withdrawing: .skipFailed)

        let category = "core.data-wipe"
        expectEntry(.debug, category, "Running step \(token("alice-posts")) in the withdraw phase")
        expectEntry(.error, category, "Step \(token("alice-posts")) failed: PlannedFailure")
        expectEntry(.warning, category, "A withdraw step failed: erasing nothing, and the wipe stays pending")
        expectEntry(.warning, category, "Skipped the withdraw step \(token("alice-posts")): erasing anyway, as asked")
        expectNothingPersonal()
    }

    @Test func erasingAnywayWhileAWipeMustWithdrawLogsWaitingForIt() async {
        let gate = Gate()
        let wipe = DataWipe(
            steps: [DataWipe.Step("alice-posts", phase: .withdraw) { await gate.wait() }],
            journal: InMemoryKeyValueStore(),
            log: log
        )
        // The step can't finish until the gate opens, so the first wipe is still under way for the second call.
        let first = await wipe.start(everyStep: true)
        let anyway = await wipe.start(everyStep: true, withdrawing: .skipFailed)
        await gate.open()
        _ = await (first.value, anyway.value)
        expectEntry(
            .debug,
            "core.data-wipe",
            "Erasing anyway once the wipe under way ends: its withdraw steps must succeed"
        )
        expectNothingPersonal()
    }
}
