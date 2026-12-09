import Synchronization

/// A value anyone can read at once, and a stream of its changes for each reader.
///
/// Every stream starts with the value at the moment it's made, then gets each change in order. Changes are handed out
/// under the lock that sets them, so no stream sees an older value after a newer one. It doesn't log: the type that
/// owns the value logs its changes.
final class StateBroadcast<Value: Sendable & Equatable>: Sendable {
    private struct Storage {
        var value: Value
        var watchers: [UInt64: AsyncStream<Value>.Continuation] = [:]
        var lastID: UInt64 = 0
    }

    /// How many values a stream keeps for a reader that falls behind: older ones are dropped, the newest kept.
    static var bufferSize: Int { 64 }

    private let storage: Mutex<Storage>

    init(_ value: Value) {
        storage = Mutex(Storage(value: value))
    }

    deinit {
        let watchers = storage.withLock { Array($0.watchers.values) }
        watchers.forEach { $0.finish() }
    }

    /// The current value.
    var value: Value {
        storage.withLock { $0.value }
    }

    /// Sets the value and hands it to every stream. Returns the value it replaced, or nil when it was already `value`,
    /// which is then handed to no one.
    @discardableResult
    func set(_ value: Value) -> Value? {
        storage.withLock { storage in
            guard storage.value != value else { return nil }
            let previous = storage.value
            storage.value = value
            storage.watchers.values.forEach { $0.yield(value) }
            return previous
        }
    }

    /// A stream of the current value and each change after it, until it's dropped.
    func makeStream() -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Value.self,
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
        storage.withLock { storage in
            continuation.yield(storage.value)
            storage.watchers[id] = continuation
        }
        return stream
    }
}
