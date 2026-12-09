import Synchronization

/// Keeps the most recent log entries in memory: for tests, and for a diagnostics screen or export.
///
/// Once it holds ``capacity`` entries, each new one pushes out the oldest, so memory stays bounded however long the
/// app runs. Export what it holds as JSON Lines with `entries.jsonLines()`.
///
/// ```swift
/// let diagnostics = InMemoryLogSink(capacity: 5_000)
/// let log = Log(category: "app", sink: FanOutLogSink([SystemLogSink(subsystem: "com.example.app"), diagnostics]))
/// let export = diagnostics.entries.jsonLines()
/// ```
public final class InMemoryLogSink: LogSink {
    /// The most entries the sink keeps.
    public let capacity: Int

    private let ring: Mutex<Ring<LogEntry>>

    /// Creates a sink that keeps at most `capacity` entries, the most recent ones.
    ///
    /// - Precondition: `capacity` is at least 1.
    public init(capacity: Int = 10_000) {
        precondition(capacity >= 1, "An in-memory log sink keeps at least one entry.")
        self.capacity = capacity
        ring = Mutex(Ring(capacity: capacity))
    }

    /// Keeps an entry, pushing out the oldest one when the sink is full.
    public func record(_ entry: LogEntry) {
        ring.withLock { $0.append(entry) }
    }

    /// The entries kept, oldest first.
    public var entries: [LogEntry] {
        ring.withLock { $0.elements }
    }

    /// Forgets every entry kept, and the memory they used.
    public func removeAll() {
        ring.withLock { $0.removeAll() }
    }
}

/// A fixed number of the most recent elements: appending to a full ring overwrites the oldest, in constant time.
struct Ring<Element> {
    let capacity: Int
    private var storage: [Element] = []
    /// Where the oldest element is, once the ring is full.
    private var start = 0

    init(capacity: Int) {
        self.capacity = capacity
    }

    /// The elements, oldest first.
    var elements: [Element] {
        Array(storage[start...] + storage[..<start])
    }

    mutating func append(_ element: Element) {
        if storage.count < capacity {
            storage.append(element)
        } else {
            storage[start] = element
            start = (start + 1) % capacity
        }
    }

    mutating func removeAll() {
        storage = []
        start = 0
    }
}
