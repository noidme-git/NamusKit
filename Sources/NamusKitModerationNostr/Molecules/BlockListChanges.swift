import NamusKitModeration
import Synchronization

/// The streams of a block list store's remote changes: each stream gets the changes handed out from the moment it was
/// made, and ends when the store goes.
final class BlockListChanges: Sendable {
    private struct State {
        var lastID: UInt64 = 0
        var continuations: [UInt64: AsyncStream<BlockList.Snapshot>.Continuation] = [:]
    }

    private let state = Mutex(State())

    deinit {
        for continuation in state.withLock({ Array($0.continuations.values) }) {
            continuation.finish()
        }
    }

    /// A stream of the changes handed out from now on.
    func makeStream() -> AsyncStream<BlockList.Snapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: BlockList.Snapshot.self)
        let id = state.withLock { state in
            state.lastID += 1
            state.continuations[state.lastID] = continuation
            return state.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.continuations.removeValue(forKey: id) }
        }
        return stream
    }

    /// Hands `snapshot` to every stream.
    func yield(_ snapshot: BlockList.Snapshot) {
        for continuation in state.withLock({ Array($0.continuations.values) }) {
            continuation.yield(snapshot)
        }
    }
}
