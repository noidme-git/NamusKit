import Synchronization

/// Values handed to every stream made from it, in order, from any thread: each of the mesh's messages, to every
/// reader.
///
/// Values are handed out one at a time, in the order they're given, so no stream sees an older value after a newer
/// one; and outside the lock that holds the streams, so a reader can stop its stream while a value is on its way to
/// it. The mesh's state isn't one: it's Core's `StateBroadcast`.
final class FanOut<Element: Sendable>: Sendable {
    private struct Storage {
        var subscribers: [UInt64: AsyncStream<Element>.Continuation] = [:]
        var lastID: UInt64 = 0
        var isFinished = false
    }

    private let storage = Mutex(Storage())
    /// Held while a value, or the end, is handed to the streams, so they go one at a time, in the order they're given.
    /// It's never taken under `storage`, nor when a stream ends, so a stream can end while a value is handed to it.
    private let handOut = Mutex(())
    private let bufferSize: Int

    /// Creates a fan-out whose streams keep up to `bufferSize` values a reader hasn't taken, dropping the oldest.
    init(bufferingNewest bufferSize: Int) {
        self.bufferSize = bufferSize
    }

    /// A stream of every value from now on, until it's dropped or the fan-out finishes.
    func makeStream() -> AsyncStream<Element> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Element.self,
            bufferingPolicy: .bufferingNewest(bufferSize)
        )
        let id = storage.withLock { storage in
            storage.lastID += 1
            return storage.lastID
        }
        continuation.onTermination = { [weak self] _ in
            self?.storage.withLock { storage in
                _ = storage.subscribers.removeValue(forKey: id)
            }
        }
        let isFinished = storage.withLock { storage in
            if !storage.isFinished {
                storage.subscribers[id] = continuation
            }
            return storage.isFinished
        }
        if isFinished {
            continuation.finish()
        }
        return stream
    }

    /// Hands `element` to every stream.
    func yield(_ element: Element) {
        handOut.withLock { _ in
            let subscribers = storage.withLock { Array($0.subscribers.values) }
            for subscriber in subscribers {
                subscriber.yield(element)
            }
        }
    }

    /// Ends every stream, and every stream made later at once.
    func finish() {
        handOut.withLock { _ in
            let subscribers = storage.withLock { storage in
                storage.isFinished = true
                defer { storage.subscribers = [:] }
                return Array(storage.subscribers.values)
            }
            for subscriber in subscribers {
                subscriber.finish()
            }
        }
    }
}
