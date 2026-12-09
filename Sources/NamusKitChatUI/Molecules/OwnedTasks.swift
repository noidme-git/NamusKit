import Synchronization

/// The tasks a model runs on its own, one for each job: starting a job's task cancels the one before it, and every
/// task is cancelled when the model stops or goes, so none outlives it.
///
/// It's a lock-guarded box rather than the model's own state, so the model's deinitialiser, which runs off the main
/// actor, can still cancel them.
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

    /// Whether `job` has a task that hasn't been cancelled.
    func isRunning(_ job: Job) -> Bool {
        tasks.withLock { $0[job].map { !$0.isCancelled } ?? false }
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

    deinit {
        cancelAll()
    }
}
