import Synchronization

/// A state anyone can read at once, and a stream of its changes for each reader: how a service shares where it is
/// without making a reader wait on it.
///
/// Every stream starts with the state at the moment it's made, then gets each change in order. Changes are handed out
/// one at a time, in the order they're set, so no stream sees an older state after a newer one; and outside the lock
/// that holds the state, so a reader can read it, or stop its stream, while a change is on its way to it. A reader
/// that falls more than ``bufferSize`` changes behind loses the oldest it hasn't read, never the newest.
///
/// Once the broadcast finishes, as when a service ends for good, or once it's released, every stream ends, and a
/// stream made after it finished gets the last state and ends. It doesn't log: the type that owns the state logs its
/// changes.
package final class StateBroadcast<State: Sendable & Equatable>: Sendable {
    private typealias Waiter = (count: Int, continuation: CheckedContinuation<Void, Never>)
    /// A change of state: the state it replaced, and the streams to hand the new one.
    private typealias Change = (previous: State, watchers: [AsyncStream<State>.Continuation])

    private struct Storage {
        var state: State
        var watchers: [UInt64: AsyncStream<State>.Continuation] = [:]
        var lastID: UInt64 = 0
        var isFinished = false
        /// The tasks waiting for a number of streams, and the number each waits for.
        var waiters: [Waiter] = []
    }

    /// How many changes a stream keeps for a reader that falls behind: older ones are dropped, the newest kept.
    package let bufferSize: Int

    private let storage: Mutex<Storage>
    /// Held while a change, or the end, is handed to the streams, so they go one at a time, in the order they're set.
    /// It's never taken under `storage`, nor when a stream ends, so a stream can end while a change is handed to it.
    private let handOut = Mutex(())

    /// Creates a broadcast of `state`, whose streams each keep up to `bufferSize` changes their reader hasn't taken:
    /// 64 by default, or 1 for readers that need only the newest state, however far they fall behind.
    package init(_ state: State, bufferingNewest bufferSize: Int = 64) {
        self.bufferSize = bufferSize
        storage = Mutex(Storage(state: state))
    }

    deinit {
        finish()
    }

    /// The state now.
    package var state: State {
        storage.withLock { $0.state }
    }

    /// How many streams are open now.
    package var watcherCount: Int {
        storage.withLock { $0.watchers.count }
    }

    /// Sets the state and hands it to every stream. Setting the state it has already does nothing.
    ///
    /// - Returns: The state it replaced, or nil when it was `state` already.
    @discardableResult
    package func publish(_ state: State) -> State? {
        handOut.withLock { _ in
            let change = storage.withLock { storage -> Change? in
                guard storage.state != state else { return nil }
                let previous = storage.state
                storage.state = state
                return (previous, Array(storage.watchers.values))
            }
            guard let change else { return nil }
            for watcher in change.watchers {
                watcher.yield(state)
            }
            return change.previous
        }
    }

    /// A stream of the state now and each change after it, until the reader stops or the broadcast finishes.
    package func makeStream() -> AsyncStream<State> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: State.self,
            bufferingPolicy: .bufferingNewest(bufferSize)
        )
        let id = storage.withLock { storage in
            storage.lastID += 1
            return storage.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLock { _ = $0.watchers.removeValue(forKey: id) }
        }
        let (isFinished, ready) = storage.withLock { storage -> (Bool, [Waiter]) in
            // Under the lock, so a later change comes after it; the stream has no reader yet, so this wakes no one.
            continuation.yield(storage.state)
            guard !storage.isFinished else { return (true, []) }
            storage.watchers[id] = continuation
            let count = storage.watchers.count
            defer { storage.waiters.removeAll { $0.count <= count } }
            return (false, storage.waiters.filter { $0.count <= count })
        }
        if isFinished {
            continuation.finish()
        }
        for waiter in ready {
            waiter.continuation.resume()
        }
        return stream
    }

    /// Ends every stream, and every stream made later after its first state.
    package func finish() {
        let waiters = handOut.withLock { _ in
            let (watchers, waiters) = storage.withLock { storage in
                storage.isFinished = true
                defer {
                    storage.watchers = [:]
                    storage.waiters = []
                }
                return (Array(storage.watchers.values), storage.waiters)
            }
            for watcher in watchers {
                watcher.finish()
            }
            return waiters
        }
        for waiter in waiters {
            waiter.continuation.resume()
        }
    }

    /// Returns once at least `count` streams are open, so a test knows a reader is waiting before it changes the
    /// state; or once the broadcast finishes, when no more open.
    package func waitForWatchers(count: Int) async {
        await withCheckedContinuation { continuation in
            let isDone = storage.withLock { storage in
                guard !storage.isFinished, storage.watchers.count < count else { return true }
                storage.waiters.append((count, continuation))
                return false
            }
            if isDone {
                continuation.resume()
            }
        }
    }
}
