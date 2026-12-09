import Synchronization

/// Values handed to every stream made from it, in order, from any thread.
///
/// A fan-out made with a latest value keeps it: ``latest`` reads it at once, and each new stream starts with it.
/// Values are handed out under the lock that sets them, so no stream sees an older value after a newer one.
final class FanOut<Element: Sendable>: Sendable {
    private struct Storage {
        var latest: Element?
        var subscribers: [UInt64: AsyncStream<Element>.Continuation] = [:]
        var lastID: UInt64 = 0
        var isFinished = false
    }

    private let storage: Mutex<Storage>
    private let bufferSize: Int

    /// Creates a fan-out whose streams keep up to `bufferSize` values a reader hasn't taken, dropping the oldest,
    /// and that starts with `latest` when it's given.
    init(bufferingNewest bufferSize: Int, latest: Element? = nil) {
        self.bufferSize = bufferSize
        storage = Mutex(Storage(latest: latest))
    }

    /// The latest value, for a fan-out made with one.
    var latest: Element? {
        storage.withLock { $0.latest }
    }

    /// A stream of the latest value, if the fan-out keeps one, and every value after it, until it's dropped or the
    /// fan-out finishes.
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
            if let latest = storage.latest {
                continuation.yield(latest)
            }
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

    /// Hands `element` to every stream, and keeps it as the latest value when the fan-out keeps one.
    func yield(_ element: Element) {
        storage.withLock { storage in
            if storage.latest != nil {
                storage.latest = element
            }
            for subscriber in storage.subscribers.values {
                subscriber.yield(element)
            }
        }
    }

    /// Ends every stream, and every stream made later after its latest value.
    func finish() {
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
