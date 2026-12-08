import Foundation

/// Erases what an app keeps, step by step, and finishes the job even when the app is closed halfway through.
///
/// Steps run phase by phase, and within a phase in the order given. A step that fails doesn't stop the others: the
/// ``Report`` says which failed. Before the first step, the wipe notes in its journal that it's under way, and it
/// clears the note only once every step has succeeded. So if the app crashes or is closed halfway, or a step fails,
/// ``isPending`` stays true, and the app should run the wipe again at its next launch, before anything else starts:
///
/// ```swift
/// let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: settings)
/// if wipe.isPending {
///     let report = await wipe.run()
/// }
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
        /// The work.
        let action: @Sendable () async throws -> Void

        /// Creates a step.
        ///
        /// - Parameters:
        ///   - id: A name for the step, unique among a wipe's steps, such as "messages".
        ///   - phase: When the step runs; ``Phase/erase`` by default.
        ///   - erase: The work. Throw when it didn't finish, so the wipe stays pending and runs it again.
        public init(_ id: String, phase: Phase = .erase, erase: @escaping @Sendable () async throws -> Void) {
            self.id = id
            self.phase = phase
            action = erase
        }
    }

    /// A step that failed, and what it threw.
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
    /// The wipe under way, which another call to `run()` joins.
    private var running: Task<Report, Never>?

    /// Creates a wipe.
    ///
    /// - Parameters:
    ///   - steps: What to stop and erase. They run phase by phase, in this order within a phase.
    ///   - journal: Where the wipe notes that it's under way. It must outlive the app's process, so a store on disk.
    ///   - journalKey: The key the note is saved under.
    public init(steps: [Step], journal: any KeyValueStore, journalKey: String = "data-wipe.pending") {
        self.steps = steps.enumerated()
            .sorted { ($0.element.phase, $0.offset) < ($1.element.phase, $1.offset) }
            .map(\.element)
        self.journal = journal
        self.journalKey = journalKey
    }

    /// Whether a wipe started and hasn't yet finished every step: the app was closed during it, or a step failed.
    /// Run the wipe again before the app starts its usual work.
    public nonisolated var isPending: Bool {
        journal.data(for: journalKey) != nil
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
            do {
                try await step.action()
                succeeded.append(step.id)
            } catch {
                failures.append(Failure(step: step.id, error: error))
            }
            // The step may have erased the store that holds the journal.
            notePending()
        }
        if failures.isEmpty {
            journal.set(nil, for: journalKey)
        }
        return Report(succeeded: succeeded, failures: failures)
    }

    private func notePending() {
        journal.set(Data([1]), for: journalKey)
    }
}
