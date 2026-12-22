import Synchronization

/// A state anyone can read at once, and a stream of its changes for each reader: how a service shares where it is
/// without making a reader wait on it.
///
/// Every stream starts with the state at the moment it's made, then gets each change in order. Changes are handed out
/// under the lock that sets them, so no stream sees an older state after a newer one. A reader that falls more than
/// ``bufferSize`` changes behind loses the oldest it hasn't read, never the newest.
///
/// Once the broadcast finishes, as when a service ends for good, or once it's released, every stream ends, and a
/// stream made after it finished gets the last state and ends. It doesn't log: the type that owns the state logs its
/// changes.
package final class StateBroadcast<State: Sendable & Equatable>: Sendable {
    private typealias Waiter = (count: Int, continuation: CheckedContinuation<Void, Never>)

    private struct Storage {
        var state: State
        var watchers: [UInt64: AsyncStream<State>.Continuation] = [:]
        var lastID: UInt64 = 0
        var isFinished = false
        /// The tasks waiting for a number of streams, and the number each waits for.
        var waiters: [Waiter] = []
    }

    /// How many changes a stream keeps for a reader that falls behind: older ones are dropped, the newest kept.
    package static var bufferSize: Int { 64 }

    private let storage: Mutex<Storage>

    /// Creates a broadcast of `state`.
    package init(_ state: State) {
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
        storage.withLock { storage in
            guard storage.state != state else { return nil }
            let previous = storage.state
            storage.state = state
            for watcher in storage.watchers.values {
                watcher.yield(state)
            }
            return previous
        }
    }

    /// A stream of the state now and each change after it, until the reader stops or the broadcast finishes.
    package func makeStream() -> AsyncStream<State> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: State.self,
            bufferingPolicy: .bufferingNewest(Self.bufferSize)
        )
        let id = storage.withLock { storage in
            storage.lastID += 1
            return storage.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLock { _ = $0.watchers.removeValue(forKey: id) }
        }
        let (isFinished, ready) = storage.withLock { storage -> (Bool, [Waiter]) in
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
