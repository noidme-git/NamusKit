import Synchronization

/// A stand-in for the system's network in tests: it reports the paths the test sets.
///
/// ```swift
/// let network = ScriptedNetworkMonitor(path: NetworkPath(interface: .wifi))
/// let connection = WebSocketConnection(request: request, connector: server, networkMonitor: network)
/// network.setPath(NetworkPath(interface: .cellular))
/// ```
///
/// Every stream starts with the path set last, so a path set before the connection starts watching isn't missed. Each
/// path set is reported, the one reported last too, as the system reports a path again when something else about it
/// changes. Paths are handed out one at a time, in the order they're set, and outside the lock that holds them, so a
/// reader can stop watching while a path is on its way to it.
public final class ScriptedNetworkMonitor: NetworkMonitor {
    private struct State {
        var path: NetworkPath
        var watchers: [UInt64: AsyncStream<NetworkPath>.Continuation] = [:]
        var lastID: UInt64 = 0
    }

    private let state: Mutex<State>
    /// Held while a path is handed to the streams, so they go one at a time, in the order they're set. It's never taken
    /// under `state`, nor when a stream ends, so a stream can end while a path is handed to it.
    private let handOut = Mutex(())

    /// Creates a monitor that reports `path` until the test sets another.
    ///
    /// - Parameter path: The path to report first; Wi-Fi by default.
    public init(path: NetworkPath = NetworkPath(interface: .wifi)) {
        state = Mutex(State(path: path))
    }

    /// The path set last.
    public var path: NetworkPath {
        state.withLock { $0.path }
    }

    /// How many streams are watching the path now.
    public var watcherCount: Int {
        state.withLock { $0.watchers.count }
    }

    /// Reports `path` to every stream watching, as the system reports a new path.
    public func setPath(_ path: NetworkPath) {
        handOut.withLock { _ in
            let watchers = state.withLock { state in
                state.path = path
                return Array(state.watchers.values)
            }
            for watcher in watchers {
                watcher.yield(path)
            }
        }
    }

    /// The path set last, and then each path the test sets.
    public func pathUpdates() -> AsyncStream<NetworkPath> {
        let (stream, continuation) = AsyncStream.makeStream(of: NetworkPath.self)
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { state in
                _ = state.watchers.removeValue(forKey: id)
            }
        }
        state.withLock { state in
            state.watchers[id] = continuation
            continuation.yield(state.path)
        }
        return stream
    }
}
