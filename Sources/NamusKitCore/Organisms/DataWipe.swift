import Foundation

/// Erases what an app keeps, step by step, and finishes the job even when the app is closed halfway through.
///
/// Steps run one at a time, phase by phase, and within a phase in the order given. A step that fails doesn't stop the
/// others, and neither does a step that runs past its ``Step/timeLimit``: the wipe cancels it, counts it as failed
/// with ``CoreError/timedOut``, and goes on without waiting for it to stop. The ``Report`` says which steps failed.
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
/// retrying it, and returns without throwing. A step that waits on something that may not answer, such as another
/// part of the app, gets a time limit; when it runs out, the wipe cancels the step and counts it as failed, and the
/// next ``resume()`` runs it again:
///
/// ```swift
/// registry.add(DataWipe.Step("server copies") { await uploads.deleteCopiesWhenOnline() })
/// registry.add(DataWipe.Step("calls", phase: .stop, timeLimit: .seconds(2)) { await calls.endAll() })
/// ```
///
/// Calling ``run()`` or ``resume()`` while a wipe is running joins that wipe rather than starting another, except that
/// ``run()`` lets a resumed wipe end and then runs every step. A wipe that has started isn't cancelled with the task
/// that started it.
public actor DataWipe {
    /// When a step runs, relative to the others.
    public enum Phase: Sendable, Comparable, CaseIterable {
        /// Stops work that could write or send new data while the wipe runs: calls, uploads, recordings, timers.
        case stop
        /// Erases data: databases, files, caches, and copies kept on servers.
        case erase
        /// Erases what earlier steps may still need: keys and credentials, settings, and the log itself.
        case finish
    }

    /// One thing a wipe stops or erases.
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
        /// How long the wipe waits for the step before giving up on it, or nil to wait until it returns.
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
        /// What the step threw.
        public let error: any Error
    }

    /// What a wipe did.
    public struct Report: Sendable {
        /// The IDs of the steps that succeeded, in the order they ran.
        public let succeeded: [String]
        /// The steps that failed, in the order they ran.
        public let failures: [Failure]

        /// Whether every step that ran succeeded, so no wipe is pending.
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
    ///   - steps: What to stop and erase. They run phase by phase, in this order within a phase.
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
    /// step is already running, this waits for it and returns its report; when a resumed wipe is running, this lets it
    /// end and then runs every step.
    public func run() async -> Report {
        await start(everyStep: true).value
    }

    /// Runs the steps a pending wipe hasn't finished and reports what happened; does nothing when none is pending.
    ///
    /// Call it at launch, before the app starts its usual work. It runs only the steps the journal lists, so data saved
    /// since the other steps finished stays, and drops any the wipe no longer has. A note that doesn't list its steps,
    /// as an older version's doesn't, runs every step. When a wipe is already running, this waits for it and returns
    /// its report.
    public func resume() async -> Report {
        await start(everyStep: false).value
    }

    /// The wipe that runs the steps asked for: the one under way when it covers them, or a new one.
    ///
    /// A new wipe runs in a task of its own, so cancelling a caller doesn't cancel it. One that runs every step waits
    /// for a resumed wipe under way to end first.
    func start(everyStep: Bool) -> Task<Report, Never> {
        if let current, current.runsEveryStep || !everyStep {
            log.debug("Joined the wipe under way")
            return current.task
        }
        lastRunNumber += 1
        let number = lastRunNumber
        let earlier = current?.task
        if earlier != nil {
            log.debug("Running every step once the resumed wipe under way ends")
        }
        let task = Task {
            _ = await earlier?.value
            return await self.runSteps(everyStep: everyStep, number: number)
        }
        current = Run(number: number, runsEveryStep: everyStep, task: task)
        return task
    }

    private func runSteps(everyStep: Bool, number: Int) async -> Report {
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
            return Report(succeeded: [], failures: [])
        }
        var unfinished = chosen.map(\.id)
        note(unfinished)
        var succeeded: [String] = []
        var failures: [Failure] = []
        for step in chosen {
            log.debug("Running step \(redacted: step.id) in the \(public: step.phase.name) phase")
            switch await perform(step) {
            case .succeeded:
                log.debug("Step \(redacted: step.id) finished")
                succeeded.append(step.id)
                if let index = unfinished.firstIndex(of: step.id) {
                    unfinished.remove(at: index)
                }
            case .failed(let error):
                // Whatever the step threw, CoreError.timedOut included: it returned, so nothing was left behind.
                failures.append(Failure(stepID: step.id, error: error))
                log.error("Step \(redacted: step.id) failed: \(error)")
            case .timedOut(let timeLimit):
                failures.append(Failure(stepID: step.id, error: CoreError.timedOut))
                log.error("Step \(redacted: step.id) ran past its time limit of \(timeLimit): left it behind")
            }
            // Noted after every step, as the step may have erased the store that holds the journal.
            note(unfinished)
        }
        log.info("Wipe ended: \(succeeded.count) steps finished, \(failures.count) failed")
        return Report(succeeded: succeeded, failures: failures)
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
    /// A step with a time limit runs in a task of its own, not a child task: a task group waits for its children
    /// however long they take, and the wipe must be able to leave behind a step that doesn't stop when cancelled.
    private func perform(_ step: Step) async -> StepOutcome {
        guard let timeLimit = step.timeLimit else {
            do {
                try await step.action()
                return .succeeded
            } catch {
                return .failed(error)
            }
        }
        let (outcomes, continuation) = AsyncStream.makeStream(
            of: StepOutcome.self,
            bufferingPolicy: .bufferingOldest(1)
        )
        let work = Task {
            do {
                try await step.action()
                continuation.yield(.succeeded)
            } catch {
                continuation.yield(.failed(error))
            }
        }
        let stopwatch = stopwatch
        let timer = Task {
            do {
                try await stopwatch.sleep(for: timeLimit)
                continuation.yield(.timedOut(after: timeLimit))
            } catch {
                // Cancelled: the step finished first.
            }
        }
        // The stream keeps only the first outcome, whichever task sends it.
        var first = StepOutcome.timedOut(after: timeLimit)
        for await outcome in outcomes {
            first = outcome
            break
        }
        continuation.finish()
        timer.cancel()
        if case .timedOut = first {
            work.cancel()
        }
        return first
    }

    /// A wipe under way.
    private struct Run {
        /// Which wipe it is: each one started gets the next number.
        let number: Int
        /// Whether it runs every step, rather than the ones a pending wipe hadn't finished.
        let runsEveryStep: Bool
        /// The work, which later calls to ``DataWipe/run()`` or ``DataWipe/resume()`` join.
        let task: Task<Report, Never>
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
        case .stop: "stop"
        case .erase: "erase"
        case .finish: "finish"
        }
    }
}
