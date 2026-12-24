import Synchronization

/// A block list store in memory, for tests and previews: it keeps the last snapshot saved, counts the saves, and
/// stands in for another device with ``receive(_:)``.
///
/// ```swift
/// let store = InMemoryBlockListStore()
/// let blocks = BlockList(store: store, clock: clock)
/// try await blocks.start()
/// store.receive(otherDevicesList)   // merged into `blocks` as it comes
/// ```
///
/// It doesn't log, as no stand-in does.
public final class InMemoryBlockListStore: BlockListStore {
    private struct State {
        var snapshot: BlockList.Snapshot?
        var saveCount = 0
        var lastID: UInt64 = 0
        var watchers: [UInt64: AsyncStream<BlockList.Snapshot>.Continuation] = [:]
    }

    private let state: Mutex<State>

    /// Creates a store holding `snapshot`, as if it had been saved; nothing by default.
    public init(_ snapshot: BlockList.Snapshot? = nil) {
        state = Mutex(State(snapshot: snapshot))
    }

    deinit {
        let watchers = state.withLock { Array($0.watchers.values) }
        for watcher in watchers {
            watcher.finish()
        }
    }

    /// What the store holds: the last snapshot saved or received, or nil when none is.
    public var snapshot: BlockList.Snapshot? {
        state.withLock { $0.snapshot }
    }

    /// How many times the list saved.
    public var saveCount: Int {
        state.withLock { $0.saveCount }
    }

    /// Takes `snapshot` as another device's save: the store holds it, and every stream of ``remoteChanges()`` gets it.
    public func receive(_ snapshot: BlockList.Snapshot) {
        let watchers = state.withLock { state in
            state.snapshot = snapshot
            return Array(state.watchers.values)
        }
        for watcher in watchers {
            watcher.yield(snapshot)
        }
    }

    /// The snapshot the store holds, or nil when none is.
    public func load() async throws(ModerationError) -> BlockList.Snapshot? {
        snapshot
    }

    /// Holds `snapshot` in place of the one before, and counts the save.
    public func save(_ snapshot: BlockList.Snapshot) async throws(ModerationError) {
        state.withLock { state in
            state.snapshot = snapshot
            state.saveCount += 1
        }
    }

    /// Forgets the snapshot it holds.
    public func remove() async throws(ModerationError) {
        state.withLock { $0.snapshot = nil }
    }

    /// The snapshots ``receive(_:)`` takes from now on, until the store goes.
    public func remoteChanges() -> AsyncStream<BlockList.Snapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: BlockList.Snapshot.self)
        let id = state.withLock { state in
            state.lastID += 1
            state.watchers[state.lastID] = continuation
            return state.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.watchers.removeValue(forKey: id) }
        }
        return stream
    }
}
