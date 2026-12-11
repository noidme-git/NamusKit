import Synchronization

/// The tasks a model runs on its own, one for each key: running a key's task cancels the one before it, and every
/// task is cancelled when the model stops or goes, so none outlives it.
///
/// It's a lock-guarded box rather than the model's own state, so it can cancel its tasks as the model is released,
/// off the main actor.
final class OwnedTasks<Key: Hashable & Sendable>: Sendable {
    private let tasks = Mutex<[Key: Task<Void, Never>]>([:])

    /// Runs `task` as `key`'s, cancelling the one it replaces.
    func run(_ key: Key, _ task: Task<Void, Never>) {
        let replaced = tasks.withLock { $0.updateValue(task, forKey: key) }
        replaced?.cancel()
    }

    /// The task running as `key`'s, or the last that ran, until it's replaced or cancelled.
    func task(for key: Key) -> Task<Void, Never>? {
        tasks.withLock { $0[key] }
    }

    /// Cancels `key`'s task, if it has one.
    func cancel(_ key: Key) {
        tasks.withLock { $0.removeValue(forKey: key) }?.cancel()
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
