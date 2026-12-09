import Foundation
import NamusKitCore
import Synchronization

/// Hands each setting change to every stream that follows them, from any thread, and forgets a stream once whoever
/// follows it stops.
///
/// It writes under the settings model's category, with the model's log.
final class ChangeBroadcast: Sendable {
    private let continuations = Mutex<[UUID: AsyncStream<SettingChange>.Continuation]>([:])
    private let log: Log

    init(log: Log) {
        self.log = log
    }

    /// A new stream of the changes from now on.
    func stream() -> AsyncStream<SettingChange> {
        let (stream, continuation) = AsyncStream<SettingChange>.makeStream(bufferingPolicy: .unbounded)
        let id = UUID()
        continuation.onTermination = { [weak self] _ in
            self?.end(id)
        }
        let count = continuations.withLock { continuations in
            continuations[id] = continuation
            return continuations.count
        }
        log.debug("A change stream started; \(count) following")
        return stream
    }

    /// Hands `changes` to every stream, in order.
    func send(_ changes: [SettingChange]) {
        guard !changes.isEmpty else { return }
        let current = continuations.withLock { Array($0.values) }
        for continuation in current {
            for change in changes {
                continuation.yield(change)
            }
        }
    }

    /// Ends every stream, as the model goes away.
    func finishAll() {
        let current = continuations.withLock { continuations in
            defer { continuations.removeAll() }
            return Array(continuations.values)
        }
        for continuation in current {
            continuation.finish()
        }
    }

    private func end(_ id: UUID) {
        let count = continuations.withLock { continuations in
            continuations[id] = nil
            return continuations.count
        }
        log.debug("A change stream ended; \(count) following")
    }
}
