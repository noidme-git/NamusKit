import Synchronization

/// A connection's state as a value anyone can read at once, and a stream of its changes for each reader.
///
/// Every stream starts with the state at the moment it's made, then gets each change in order. Changes are handed out
/// under the same lock that sets them, so no stream sees an older state after a newer one.
final class StateBroadcast: Sendable {
    typealias State = WebSocketConnection.State

    private struct Storage {
        var state: State
        var watchers: [UInt64: AsyncStream<State>.Continuation] = [:]
        var lastID: UInt64 = 0
        var isFinished = false
    }

    /// How many states a stream keeps for a reader that falls behind: older ones are dropped, the newest kept.
    private static let bufferSize = 64

    private let storage: Mutex<Storage>

    init(_ state: State) {
        storage = Mutex(Storage(state: state))
    }

    /// The current state.
    var state: State {
        storage.withLock { $0.state }
    }

    /// How many streams are following the state now.
    var watcherCount: Int {
        storage.withLock { $0.watchers.count }
    }

    /// A stream of the current state and each change after it, until it's dropped or the broadcast finishes.
    func makeStream() -> AsyncStream<State> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: State.self,
            bufferingPolicy: .bufferingNewest(Self.bufferSize)
        )
        let id = storage.withLock { storage in
            storage.lastID += 1
            return storage.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLock { storage in
                _ = storage.watchers.removeValue(forKey: id)
            }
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

    /// Sets the state and hands it to every stream. Setting the state it already has does nothing.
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
