import NamusKitCore
import Synchronization

/// The tasks a model runs on its own, one for each job: starting a job's task cancels the one before it, and every
/// task is cancelled when the model stops or goes, so none outlives it.
///
/// A model follows a stream of updates with ``follow(_:_:log:apply:)``, which owns "until stopped": once the job is
/// cancelled, no update reaches the model, not even one the stream had buffered or handed over just before.
///
/// It's a lock-guarded box rather than the model's own state, so it can cancel its tasks as the model is released,
/// off the main actor.
final class OwnedTasks<Job: Hashable & Sendable>: Sendable {
    private let tasks = Mutex<[Job: Task<Void, Never>]>([:])

    /// Runs `task` as `job`'s, cancelling the one it replaces.
    func run(_ job: Job, _ task: Task<Void, Never>) {
        let replaced = tasks.withLock { $0.updateValue(task, forKey: job) }
        replaced?.cancel()
    }

    /// Cancels `job`'s task, if it has one.
    func cancel(_ job: Job) {
        tasks.withLock { $0.removeValue(forKey: job) }?.cancel()
    }

    /// Cancels every task.
    func cancelAll() {
        let all = tasks.withLock { tasks in
            defer { tasks = [:] }
            return Array(tasks.values)
        }
        for task in all {
            task.cancel()
        }
    }

    /// Runs `job` as a task that hands each of `updates` to `apply` on the main actor, in order, until the job is
    /// cancelled or replaced, or `updates` ends.
    ///
    /// A cancelled job applies nothing more. A stream can still yield after its iterating task is cancelled: an
    /// element it had buffered, or one it handed over just before the cancel, whose turn on the main actor comes after
    /// it. Such an update is dropped, with a debug entry in `log`, so a model that stops following sees no change
    /// from then on.
    ///
    /// - Returns: The task, for a caller that waits until it's over; the job owns it either way.
    @MainActor
    @discardableResult
    func follow<Updates: AsyncSequence & Sendable>(
        _ job: Job,
        _ updates: Updates,
        log: Log,
        apply: @escaping @MainActor @Sendable (Updates.Element) -> Void
    ) -> Task<Void, Never> where Updates.Failure == Never, Updates.Element: Sendable {
        let task = Task { @MainActor in
            for await update in updates {
                guard !Task.isCancelled else {
                    log.debug("An update came after following stopped: it's dropped")
                    return
                }
                apply(update)
            }
        }
        run(job, task)
        return task
    }

    deinit {
        cancelAll()
    }
}
