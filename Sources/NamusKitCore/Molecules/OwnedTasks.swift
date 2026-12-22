import Synchronization

/// The tasks an object runs on its own, one for each key: running a key's task cancels the one before it, and every
/// task is cancelled when the object stops them or goes, so none outlives it.
///
/// A model follows a stream of updates with ``follow(_:_:log:apply:)``, which owns "until stopped": once the key's
/// task is cancelled, no update reaches the model, not even one the stream had buffered or handed over just before.
///
/// It's a lock-guarded box rather than the owner's own state, so it can cancel its tasks as the owner is released,
/// off the owner's actor. It doesn't log, but for an update it drops: the owner logs what each task does.
package final class OwnedTasks<Key: Hashable & Sendable>: Sendable {
    private let tasks = Mutex<[Key: Task<Void, Never>]>([:])

    /// Creates an empty box.
    package init() {}

    deinit {
        cancelAll()
    }

    /// Runs `task` as `key`'s, cancelling the one it replaces.
    package func run(_ key: Key, _ task: Task<Void, Never>) {
        let replaced = tasks.withLock { $0.updateValue(task, forKey: key) }
        replaced?.cancel()
    }

    /// The task running as `key`'s, or the last that ran, until it's replaced, cancelled or finished.
    package func task(for key: Key) -> Task<Void, Never>? {
        tasks.withLock { $0[key] }
    }

    /// Cancels `key`'s task, if it has one.
    package func cancel(_ key: Key) {
        tasks.withLock { $0.removeValue(forKey: key) }?.cancel()
    }

    /// Forgets `key`'s task once it has done its work, without cancelling it: for a key that runs once.
    package func finish(_ key: Key) {
        tasks.withLock { _ = $0.removeValue(forKey: key) }
    }

    /// Cancels every task.
    package func cancelAll() {
        let all = tasks.withLock { tasks in
            defer { tasks = [:] }
            return Array(tasks.values)
        }
        for task in all {
            task.cancel()
        }
    }

    /// Runs a task as `key`'s that hands each of `updates` to `apply` on the main actor, in order, until the task is
    /// cancelled or replaced, or `updates` ends.
    ///
    /// A cancelled task applies nothing more. A stream can still yield after its iterating task is cancelled: an
    /// element it had buffered, or one it handed over just before the cancel, whose turn on the main actor comes after
    /// it. Such an update is dropped, with a debug entry in `log`, so a model that stops following sees no change
    /// from then on.
    ///
    /// - Returns: The task, for a caller that waits until it's over; the key owns it either way.
    @MainActor
    @discardableResult
    package func follow<Updates: AsyncSequence & Sendable>(
        _ key: Key,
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
        run(key, task)
        return task
    }
}
