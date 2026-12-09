import Synchronization

/// A service's state as a value anyone can read at once, and a stream of its changes for each reader, without waiting
/// on the service.
///
/// Every stream starts with the state at the moment it's made, then gets each change in order. Changes are handed out
/// under the same lock that sets them, so no stream sees an older state after a newer one. Once the broadcast
/// finishes, as when a service ends for good, every stream ends, and a stream made later gets the last state and ends.
final class StateBroadcast<State: Sendable & Equatable>: Sendable {
    private struct Storage {
        var state: State
        var watchers: [UInt64: AsyncStream<State>.Continuation] = [:]
        var lastID: UInt64 = 0
        var isFinished = false
    }

    private let storage: Mutex<Storage>

    /// Creates a broadcast of `state`.
    init(_ state: State) {
        storage = Mutex(Storage(state: state))
    }

    /// The state now.
    var state: State {
        storage.withLock { $0.state }
    }

    /// A stream of the state now and each change after it, until the reader stops or the broadcast finishes.
    func makeStream() -> AsyncStream<State> {
        let (stream, continuation) = AsyncStream.makeStream(of: State.self)
        let id = storage.withLock { storage in
            storage.lastID += 1
            return storage.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLock { _ = $0.watchers.removeValue(forKey: id) }
        }
        let isFinished = storage.withLock { storage in
            continuation.yield(storage.state)
            if !storage.isFinished {
                storage.watchers[id] = continuation
            }
            return storage.isFinished
        }
        if isFinished {
            continuation.finish()
        }
        return stream
    }

    /// Sets the state and hands it to every stream. Setting the state it has already does nothing.
    func publish(_ state: State) {
        storage.withLock { storage in
            guard storage.state != state else { return }
            storage.state = state
            for watcher in storage.watchers.values {
                watcher.yield(state)
            }
        }
    }

    /// Ends every stream, and every stream made later after its first state.
    func finish() {
        let watchers = storage.withLock { storage in
            storage.isFinished = true
            defer { storage.watchers = [:] }
            return Array(storage.watchers.values)
        }
        for watcher in watchers {
            watcher.finish()
        }
    }
}
