import Foundation

/// Erases what an app keeps, step by step, and finishes the job even when the app is closed halfway through.
///
/// Steps run one at a time, phase by phase, and within a phase in the order given: first the steps that withdraw what
/// the app put on servers, while the keys and the network still work, then those that stop work, erase data, and
/// finish with keys and settings. A step that fails doesn't stop the others, and neither does a step that runs past
/// its ``Step/timeLimit``: the wipe cancels it, counts it as failed with ``CoreError/timedOut``, and goes on without
/// waiting for it to stop. The one exception is a withdraw step: by default, when one fails, the wipe runs the other
/// withdraw steps and erases nothing, so a later try still has the keys to sign and send what the servers need; see
/// ``WithdrawRule``. The ``Report`` says which steps failed.
///
/// The wipe keeps a note in its journal of the steps that haven't finished: it writes the note before the first step,
/// updates it after every step, and removes it once none is left. Until then ``isPending`` is true, because the app
/// was closed halfway or a step failed. At its next launch, before it starts its usual work, the app calls
/// ``resume()``, which runs only the steps the note lists, so nothing saved since the others finished is erased:
///
/// ```swift
/// let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
/// if wipe.isPending, await !wipe.resume().isComplete {
///     // Say that erasing hasn't finished, offer to try again, and don't start the app's usual work.
/// }
/// ```
///
/// While a wipe is pending, the app doesn't start its usual work: it could save data a step then erases, or use data
/// a step hasn't erased yet. So work that mustn't hold the app back, such as deleting copies kept on a server while
/// the device is offline, doesn't belong in a step that waits for it: the step hands it to the code that keeps
/// retrying it, and returns without throwing. What must reach a server before the keys go, such as a signed request
/// to delete the person's posts, is a withdraw step instead. A step that waits on something that may not answer, such
/// as another part of the app or a server, gets a time limit; when it runs out, the wipe cancels the step and counts
/// it as failed, and the next ``resume()`` runs it again:
///
/// ```swift
/// registry.add(DataWipe.Step("posts", phase: .withdraw, timeLimit: .seconds(30)) { try await posts.deleteAll() })
/// registry.add(DataWipe.Step("server copies") { await uploads.deleteCopiesWhenOnline() })
/// registry.add(DataWipe.Step("calls", phase: .stop, timeLimit: .seconds(2)) { await calls.endAll() })
/// ```
///
/// Calling ``run(withdrawing:)`` or ``resume()`` while a wipe is running joins that wipe rather than starting another,
/// except that ``run(withdrawing:)`` lets a wipe that may erase less end first, and then runs every step: a resumed
/// wipe, or one whose withdraw steps must succeed when this one is to erase anyway. A wipe that has started isn't
/// cancelled with the task that started it.
public actor DataWipe {
    /// When a step runs, relative to the others.
    public enum Phase: Sendable, Comparable, CaseIterable {
        /// Asks servers to delete what the app put there, such as posts, an account or a device's registration, while
        /// the keys and the network that doing so needs still work.
        case withdraw
        /// Stops work that could write or send new data while the wipe runs: calls, uploads, recordings, timers.
        case stop
        /// Erases data: databases, files, caches, and copies kept on servers.
        case erase
        /// Erases what earlier steps may still need: keys and credentials, settings, and the log itself.
        case finish
    }

    /// One thing a wipe withdraws, stops or erases.
    ///
    /// A step must be safe to run again: a resumed wipe runs again the steps that hadn't finished, and every new wipe
    /// runs them all.
    public struct Step: Registry.Unreplaceable {
        /// A name for the step, such as "messages", that reports and the journal use.
        ///
        /// Steps may share one, as two stores of one kit do when the kit names its step: a ``Registry`` keeps them
        /// both, each runs, the report names it once for each, and while either hasn't finished, a resumed wipe runs
        /// both again.
        public let id: String
        /// When the step runs, relative to the others.
        public let phase: Phase
        /// How long the wipe waits for the step, from when it starts the step, before giving up on it; or nil to wait
        /// until it returns.
        public let timeLimit: Duration?
        /// The work.
        let action: @Sendable () async throws -> Void

        /// Creates a step.
        ///
        /// - Parameters:
        ///   - id: A name for the step, such as "messages", that reports and the journal use.
        ///   - phase: When the step runs; ``Phase/erase`` by default.
        ///   - timeLimit: How long the wipe waits for the step before cancelling it and going on, or nil, the default,
        ///     to wait until it returns. Give one to a step that waits on something that may not answer, such as
        ///     another part of the app or a server. A step that erases what's on the device needs none: the wipe can't
        ///     stop a step it gives up on, so it would go on erasing while the app carries on.
        ///   - action: The work. Throw when it didn't finish, so the wipe stays pending and runs it again. Stop when
        ///     cancelled: a step past its time limit runs alongside the steps after it.
        public init(
            _ id: String,
            phase: Phase = .erase,
            timeLimit: Duration? = nil,
            action: @escaping @Sendable () async throws -> Void
        ) {
            self.id = id
            self.phase = phase
            self.timeLimit = timeLimit
            self.action = action
        }
    }

    /// A step that failed, and what it threw: ``CoreError/timedOut`` for a step that ran past its time limit.
    public struct Failure: Sendable {
        /// The ID of the step that failed.
        public let stepID: String
        /// The phase of the step that failed. A failure in ``Phase/withdraw`` means the wipe erased nothing, as
        /// ``WithdrawRule/mustSucceed`` says: the app may offer to try again, or to erase anyway.
        public let phase: Phase
        /// What the step threw.
        public let error: any Error
    }

    /// What a wipe does when a withdraw step fails, or runs past its time limit.
    ///
    /// A withdraw step usually needs what later phases erase: the keys to sign a request to delete the person's posts,
    /// say, and the work that sends it. So by default a wipe whose withdraw step fails erases nothing and stays
    /// pending, and the next ``DataWipe/resume()`` tries the failed withdraw steps again before anything else. When the
    /// servers can't be reached and the person still wants the device erased, the app asks for ``skipFailed``, in
    /// words of its own.
    public enum WithdrawRule: Sendable {
        /// When a withdraw step fails, the wipe runs the other withdraw steps and stops there: it erases nothing,
        /// reports the failure, and stays pending. The default.
        case mustSucceed
        /// The wipe goes on without the withdraw steps that fail and erases everything. The report names them in
        /// ``Report/skippedWithdrawals``, and no resumed wipe runs them again.
        case skipFailed
    }

    /// What a wipe did.
    public struct Report: Sendable {
        /// The IDs of the steps that succeeded, in the order they ran.
        public let succeeded: [String]
        /// The steps that failed, in the order they ran.
        public let failures: [Failure]
        /// The IDs of the withdraw steps that failed and that the wipe went on without, as ``WithdrawRule/skipFailed``
        /// asks, in the order they ran: what servers may still keep. Empty when withdrawals must succeed.
        public let skippedWithdrawals: [String]

        /// Whether every step that ran succeeded, or was a withdraw step the wipe was asked to skip, so no wipe is
        /// pending.
        public var isComplete: Bool {
            failures.isEmpty
        }
    }

    private let steps: [Step]
    private let journal: any KeyValueStore
    private let journalKey: String
    /// The clock the steps' time limits are measured on.
    private let stopwatch: Stopwatch
    private let log: Log
    /// The wipe under way, which later calls join or follow.
    private var current: Run?
    /// The number of the last wipe started, which tells a wipe from the ones after it.
    private var lastRunNumber = 0

    /// Creates a wipe.
    ///
    /// - Parameters:
    ///   - steps: What to withdraw, stop and erase. They run phase by phase, in this order within a phase.
    ///   - journal: Where the wipe notes the steps that haven't finished. It must outlive the app's process, so a
    ///     store on disk.
    ///   - journalKey: The key the note is saved under.
    ///   - clock: The clock that measures the steps' time limits.
    ///   - log: Where the wipe writes what it runs and how each step ends, under "core.data-wipe". Step IDs are
    ///     written redacted.
    public init(
        steps: [Step],
        journal: any KeyValueStore,
        journalKey: String = "data-wipe.pending",
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.steps = steps.enumerated()
            .sorted { ($0.element.phase, $0.offset) < ($1.element.phase, $1.offset) }
            .map(\.element)
        self.journal = journal
        self.journalKey = journalKey
        stopwatch = Stopwatch(clock)
        var log = log
        log.category = "core.data-wipe"
        self.log = log
    }

    /// Whether a wipe started and some of its steps haven't finished: the app was closed during it, or a step failed.
    /// Call ``resume()`` before the app starts its usual work.
    public nonisolated var isPending: Bool {
        let isPending = journal.load(journalKey) != nil
        log.debug("Pending: \(isPending)")
        return isPending
    }

    /// Runs every step and reports what happened: the wipe for a person who asks to erase everything.
    ///
    /// It runs every step even while a wipe is pending, as data saved since then has to go too. When a wipe of every
    /// step is already running, this waits for it and returns its report, unless that wipe's withdraw steps must
    /// succeed and this one is to erase anyway: then, as when a resumed wipe is running, this lets it end and then
    /// runs every step.
    ///
    /// - Parameter rule: What to do when a withdraw step fails: erase nothing, the default, or erase anyway.
    public func run(withdrawing rule: WithdrawRule = .mustSucceed) async -> Report {
        await start(everyStep: true, withdrawing: rule).value
    }

    /// Runs the steps a pending wipe hasn't finished and reports what happened; does nothing when none is pending.
    ///
    /// Call it at launch, before the app starts its usual work. It runs only the steps the journal lists, so data saved
    /// since the other steps finished stays, and drops any the wipe no longer has. A note that doesn't list its steps,
    /// as an older version's doesn't, runs every step. Withdraw steps must succeed, as ``WithdrawRule/mustSucceed``
    /// says, so a pending wipe that a withdraw step held back starts again with that step. When a wipe is already
    /// running, this waits for it and returns its report.
    public func resume() async -> Report {
        await start(everyStep: false).value
    }

    /// The wipe that runs the steps asked for under `rule`: the one under way when it answers for them, or a new one.
    ///
    /// A new wipe runs in a task of its own, so cancelling a caller doesn't cancel it. One that runs every step waits
    /// for a wipe under way that may erase less to end first.
    func start(everyStep: Bool, withdrawing rule: WithdrawRule = .mustSucceed) -> Task<Report, Never> {
        if let current, current.answers(everyStep: everyStep, withdrawing: rule) {
            log.debug("Joined the wipe under way")
            return current.task
        }
        lastRunNumber += 1
        let number = lastRunNumber
        if let current {
            if current.runsEveryStep {
                log.debug("Erasing anyway once the wipe under way ends: its withdraw steps must succeed")
            } else {
                log.debug("Running every step once the resumed wipe under way ends")
            }
        }
        let earlier = current?.task
        let task = Task {
            _ = await earlier?.value
            return await self.runSteps(everyStep: everyStep, withdrawing: rule, number: number)
        }
        current = Run(number: number, runsEveryStep: everyStep, rule: rule, task: task)
        return task
    }

    private func runSteps(everyStep: Bool, withdrawing rule: WithdrawRule, number: Int) async -> Report {
        defer {
            if current?.number == number {
                current = nil
            }
        }
        let chosen: [Step]
        if everyStep {
            chosen = steps
            log.info("Wiping every step: \(chosen.count)")
        } else if let listed = unfinishedSteps() {
            chosen = listed
            log.info("Resuming a wipe: \(chosen.count) steps unfinished")
        } else {
            log.debug("No wipe pending: nothing to resume")
            return Report(succeeded: [], failures: [], skippedWithdrawals: [])
        }
        var unfinished = chosen.map(\.id)
        note(unfinished)
        var succeeded: [String] = []
        var failures: [Failure] = []
        var skippedWithdrawals: [String] = []
        for step in chosen {
            if step.phase != .withdraw, failures.contains(where: { $0.phase == .withdraw }) {
                // Only a wipe whose withdrawals must succeed counts a failed withdraw step as a failure.
                log.warning("A withdraw step failed: erasing nothing, and the wipe stays pending")
                break
            }
            let error = await outcome(of: step)
            let isSkipped = error != nil && step.phase == .withdraw && rule == .skipFailed
            if let error, !isSkipped {
                failures.append(Failure(stepID: step.id, phase: step.phase, error: error))
            } else {
                if isSkipped {
                    log.warning("Skipped the withdraw step \(redacted: step.id): erasing anyway, as asked")
                    skippedWithdrawals.append(step.id)
                } else {
                    succeeded.append(step.id)
                }
                if let index = unfinished.firstIndex(of: step.id) {
                    unfinished.remove(at: index)
                }
            }
            // Noted after every step, as the step may have erased the store that holds the journal.
            note(unfinished)
        }
        log.info("Wipe ended: \(succeeded.count) steps finished, \(failures.count) failed")
        return Report(succeeded: succeeded, failures: failures, skippedWithdrawals: skippedWithdrawals)
    }

    /// Runs `step`, logs how it ended, and returns what it threw, ``CoreError/timedOut`` when it ran past its time
    /// limit, or nil when it succeeded.
    private func outcome(of step: Step) async -> (any Error)? {
        log.debug("Running step \(redacted: step.id) in the \(public: step.phase.name) phase")
        switch await perform(step) {
        case .succeeded:
            log.debug("Step \(redacted: step.id) finished")
            return nil
        case .failed(let error):
            // Whatever the step threw, CoreError.timedOut included: it returned, so nothing was left behind.
            log.error("Step \(redacted: step.id) failed: \(error)")
            return error
        case .timedOut(let timeLimit):
            log.error("Step \(redacted: step.id) ran past its time limit of \(timeLimit): left it behind")
            return CoreError.timedOut
        }
    }

    /// The steps the journal's note lists, every step when the note can't be read as a list, or nil without a note.
    private func unfinishedSteps() -> [Step]? {
        guard let note = journal.load(journalKey) else { return nil }
        guard let listed = try? JSONDecoder().decode([String].self, from: note) else {
            log.notice("The journal's note doesn't list its steps: resuming every step")
            return steps
        }
        let ids = Set(listed)
        let unfinished = steps.filter { ids.contains($0.id) }
        let droppedCount = ids.subtracting(unfinished.map(\.id)).count
        if droppedCount > 0 {
            log.debug("Dropped \(droppedCount) steps the journal lists that this wipe no longer has")
        }
        return unfinished
    }

    /// Notes the IDs of the steps that haven't finished, or removes the note when none is left.
    private func note(_ unfinished: [String]) {
        guard !unfinished.isEmpty else {
            journal.remove(journalKey)
            log.debug("Removed the journal's note: no step is left")
            return
        }
        let note: Data
        do {
            note = try JSONEncoder().encode(unfinished)
        } catch {
            // Saved empty, it still leaves the wipe pending, and a resume runs every step.
            log.warning("Couldn't encode the journal's note: \(error); saving it empty, so a resume runs every step")
            note = Data()
        }
        journal.save(note, to: journalKey)
        log.debug("Noted \(unfinished.count) unfinished steps")
    }

    /// Runs `step` until it returns or its time limit passes, and says which came first: the step returning, the step
    /// throwing, or the time limit, when the wipe cancels the step and leaves it behind.
    ///
    /// Core's ``Deadline`` holds a step to its limit, counted from this call, and runs it in a task of its own, so the
    /// wipe can leave behind a step that doesn't stop when cancelled. No one cancels the wipe's own task, so only the
    /// limit ends the wait early, with an error of the wipe's own that no step can throw: a step that throws
    /// ``CoreError/timedOut`` itself counts as one that threw, not one left behind.
    private func perform(_ step: Step) async -> StepOutcome {
        do {
            if let timeLimit = step.timeLimit {
                try await Deadline.run(
                    within: timeLimit,
                    on: stopwatch,
                    orThrow: { _ in LeftBehind(timeLimit: timeLimit) },
                    step.action
                )
            } else {
                try await step.action()
            }
            return .succeeded
        } catch let leftBehind as LeftBehind {
            return .timedOut(after: leftBehind.timeLimit)
        } catch {
            return .failed(error)
        }
    }

    /// Why the wipe stopped waiting for a step: its time limit passed, and it was left behind.
    private struct LeftBehind: Error {
        /// The step's time limit.
        let timeLimit: Duration
    }

    /// A wipe under way.
    private struct Run {
        /// Which wipe it is: each one started gets the next number.
        let number: Int
        /// Whether it runs every step, rather than the ones a pending wipe hadn't finished.
        let runsEveryStep: Bool
        /// What it does when a withdraw step fails.
        let rule: WithdrawRule
        /// The work, which later calls to ``DataWipe/run(withdrawing:)`` or ``DataWipe/resume()`` join.
        let task: Task<Report, Never>

        /// Whether a call for these steps, under `rule`, can take this wipe's report as its own: a resume takes any
        /// wipe's, and a call for every step takes that of a wipe of every step that erases at least as much.
        func answers(everyStep: Bool, withdrawing rule: WithdrawRule) -> Bool {
            guard everyStep else { return true }
            return runsEveryStep && (self.rule == .skipFailed || rule == .mustSucceed)
        }
    }

    /// How a step ended, as far as the wipe waited for it.
    private enum StepOutcome: Sendable {
        /// The step returned.
        case succeeded
        /// The step threw this error, whatever it is: the step returned, so nothing runs on.
        case failed(any Error)
        /// The step's time limit passed first: the wipe cancelled the step and left it behind.
        case timedOut(after: Duration)
    }
}

extension DataWipe.Phase {
    /// The phase's name, for the log.
    var name: String {
        switch self {
        case .withdraw: "withdraw"
        case .stop: "stop"
        case .erase: "erase"
        case .finish: "finish"
        }
    }
}
