import Foundation

/// Erases what an app keeps, step by step, and finishes the job even when the app is closed halfway through.
///
/// Steps run one at a time, phase by phase, and within a phase in the order given. A step that fails doesn't stop the
/// others, and neither does a step that hangs: once a step has run for its time limit, the wipe cancels it, counts it
/// as failed with ``CoreError/timedOut``, and goes on without waiting for it to stop. The ``Report`` says which steps
/// failed.
///
/// Before the first step, the wipe notes in its journal that it's under way, and it clears the note only once every
/// step has succeeded. So if the app crashes or is closed halfway, or a step fails, ``isPending`` stays true, and the
/// app should run the wipe again at its next launch, before anything else starts:
///
/// ```swift
/// let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
/// if wipe.isPending {
///     let report = await wipe.run()
/// }
/// ```
///
/// Give a step that waits on a server a time limit of its own, as short as the app can afford to wait at launch:
///
/// ```swift
/// registry.add(DataWipe.Step("server copies", timeLimit: .seconds(4)) { try await api.deleteCopies() })
/// ```
///
/// The wipe saves its note again after every step, so a step that erases the store holding the journal can't lose
/// it. Calling ``run()`` while a wipe is running joins that wipe rather than starting another, and a wipe that has
/// started isn't cancelled with the task that started it.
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
    public struct Step: Identifiable, Sendable {
        /// A name for the step, unique among a wipe's steps, such as "messages". Reports use it.
        public let id: String
        /// When the step runs, relative to the others.
        public let phase: Phase
        /// How long the step may run before the wipe gives up on it, or nil for the wipe's limit for every step.
        public let timeLimit: Duration?
        /// The work.
        let action: @Sendable () async throws -> Void

        /// Creates a step.
        ///
        /// - Parameters:
        ///   - id: A name for the step, unique among a wipe's steps, such as "messages".
        ///   - phase: When the step runs; ``Phase/erase`` by default.
        ///   - timeLimit: How long the step may run before the wipe cancels it and goes on, or nil, the default, for
        ///     the wipe's limit for every step.
        ///   - erase: The work. Throw when it didn't finish, so the wipe stays pending and runs it again. Stop when
        ///     cancelled: a step still running past its time limit runs alongside the steps after it.
        public init(
            _ id: String,
            phase: Phase = .erase,
            timeLimit: Duration? = nil,
            erase: @escaping @Sendable () async throws -> Void
        ) {
            self.id = id
            self.phase = phase
            self.timeLimit = timeLimit
            action = erase
        }
    }

    /// A step that failed, and what it threw: ``CoreError/timedOut`` for a step that ran past its time limit.
    public struct Failure: Sendable {
        /// The step's ID.
        public let step: String
        /// What the step threw.
        public let error: any Error
    }

    /// What a wipe did.
    public struct Report: Sendable {
        /// The IDs of the steps that succeeded, in the order they ran.
        public let succeeded: [String]
        /// The steps that failed, in the order they ran.
        public let failures: [Failure]

        /// Whether every step succeeded.
        public var isComplete: Bool {
            failures.isEmpty
        }
    }

    private let steps: [Step]
    private let journal: any KeyValueStore
    private let journalKey: String
    private let stepTimeLimit: Duration
    private let clock: any Clock<Duration>
    /// The wipe under way, which another call to `run()` joins.
    private var running: Task<Report, Never>?

    /// Creates a wipe.
    ///
    /// - Parameters:
    ///   - steps: What to stop and erase. They run phase by phase, in this order within a phase.
    ///   - journal: Where the wipe notes that it's under way. It must outlive the app's process, so a store on disk.
    ///   - journalKey: The key the note is saved under.
    ///   - stepTimeLimit: How long a step may run, unless it sets a time limit of its own; 10 seconds by default.
    ///   - clock: The clock that measures time limits.
    public init(
        steps: [Step],
        journal: any KeyValueStore,
        journalKey: String = "data-wipe.pending",
        stepTimeLimit: Duration = .seconds(10),
        clock: some Clock<Duration> = ContinuousClock()
    ) {
        self.steps = steps.enumerated()
            .sorted { ($0.element.phase, $0.offset) < ($1.element.phase, $1.offset) }
            .map(\.element)
        self.journal = journal
        self.journalKey = journalKey
        self.stepTimeLimit = stepTimeLimit
        self.clock = clock
    }

    /// Whether a wipe started and hasn't yet finished every step: the app was closed during it, or a step failed.
    /// Run the wipe again before the app starts its usual work.
    public nonisolated var isPending: Bool {
        journal.load(journalKey) != nil
    }

    /// Runs every step and reports what happened. The journal note is cleared only when every step succeeds.
    ///
    /// When a wipe is already running, this waits for it and returns its report instead of starting another.
    public func run() async -> Report {
        await start().value
    }

    /// The wipe under way, or a new one when none is. It runs in a task of its own, so cancelling a caller doesn't
    /// cancel it.
    func start() -> Task<Report, Never> {
        if let running {
            return running
        }
        let wipe = Task { await self.runSteps() }
        running = wipe
        return wipe
    }

    private func runSteps() async -> Report {
        defer { running = nil }
        notePending()
        var succeeded: [String] = []
        var failures: [Failure] = []
        for step in steps {
            if let error = await perform(step) {
                failures.append(Failure(step: step.id, error: error))
            } else {
                succeeded.append(step.id)
            }
            // The step may have erased the store that holds the journal.
            notePending()
        }
        if failures.isEmpty {
            journal.remove(journalKey)
        }
        return Report(succeeded: succeeded, failures: failures)
    }

    /// Runs `step` until it finishes or its time limit passes, and returns what it threw, ``CoreError/timedOut``, or
    /// nil when it succeeded.
    ///
    /// The step runs in a task of its own, not a child task: a task group waits for its children however long they
    /// take, and the wipe must be able to leave behind a step that doesn't stop when cancelled.
    private func perform(_ step: Step) async -> (any Error)? {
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
        let clock = clock
        let timeLimit = step.timeLimit ?? stepTimeLimit
        let timer = Task {
            do {
                try await clock.sleep(for: timeLimit)
                continuation.yield(.timedOut)
            } catch {
                // Cancelled: the step finished first.
            }
        }
        // The stream keeps only the first outcome, whichever task sends it.
        var first = StepOutcome.timedOut
        for await outcome in outcomes {
            first = outcome
            break
        }
        continuation.finish()
        timer.cancel()
        switch first {
        case .succeeded:
            return nil
        case .failed(let error):
            return error
        case .timedOut:
            work.cancel()
            return CoreError.timedOut
        }
    }

    private func notePending() {
        journal.save(Data([1]), to: journalKey)
    }

    /// How a step ended.
    private enum StepOutcome: Sendable {
        case succeeded
        case failed(any Error)
        case timedOut
    }
}
