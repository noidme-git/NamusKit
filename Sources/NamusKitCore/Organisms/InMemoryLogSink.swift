import Synchronization

/// Keeps the most recent log entries in memory: for tests, and for a diagnostics screen or export.
///
/// Once it holds ``capacity`` entries, each new one pushes out the oldest, so memory stays bounded however long the
/// app runs. Export what it holds as JSON Lines with `entries.jsonLines()`. A test waits for an entry that work on
/// another queue writes as it ends with ``waitForEntry(where:)``, rather than counting turns of its own.
///
/// ```swift
/// let diagnostics = InMemoryLogSink(capacity: 5_000)
/// let log = Log(category: "app", sink: FanOutLogSink([SystemLogSink(subsystem: "com.example.app"), diagnostics]))
/// let export = diagnostics.entries.jsonLines()
/// ```
public final class InMemoryLogSink: LogSink {
    /// A task waiting for an entry.
    private struct Waiter {
        let matches: @Sendable (LogEntry) -> Bool
        let continuation: CheckedContinuation<LogEntry?, Never>
    }

    /// The entries kept, and the tasks waiting for one.
    private struct State {
        var ring: Ring<LogEntry>
        var lastWaiterID: UInt64 = 0
        var waiters: [UInt64: Waiter] = [:]
    }

    /// The most entries the sink keeps.
    public let capacity: Int

    private let state: Mutex<State>

    /// Creates a sink that keeps at most `capacity` entries, the most recent ones.
    ///
    /// - Precondition: `capacity` is at least 1.
    public init(capacity: Int = 10_000) {
        precondition(capacity >= 1, "An in-memory log sink keeps at least one entry.")
        self.capacity = capacity
        state = Mutex(State(ring: Ring(capacity: capacity)))
    }

    /// Keeps an entry, pushing out the oldest one when the sink is full, and hands it to the tasks waiting for one
    /// like it.
    public func record(_ entry: LogEntry) {
        let ready = state.withLock { state in
            state.ring.append(entry)
            let ready = state.waiters.filter { $0.value.matches(entry) }
            for id in ready.keys {
                state.waiters[id] = nil
            }
            return ready.values.map(\.continuation)
        }
        for continuation in ready {
            continuation.resume(returning: entry)
        }
    }

    /// The entries kept, oldest first.
    public var entries: [LogEntry] {
        state.withLock { $0.ring.elements }
    }

    /// Forgets every entry kept, and the memory they used.
    public func removeAll() {
        state.withLock { $0.ring.removeAll() }
    }

    /// Waits until the sink keeps an entry that `matches`, the oldest one kept already included, and returns it: as
    /// a test waits for work that runs on a queue of its own and logs as it ends.
    ///
    /// The wait has no limit of its own: give the test one, such as `.timeLimit(.minutes(1))`, so an entry that never
    /// comes fails it rather than hanging.
    ///
    /// - Parameter matches: Whether an entry is the one waited for. It runs while the sink is locked, so it mustn't
    ///   use the sink.
    /// - Returns: The entry; nil when the waiting task is cancelled first.
    @discardableResult
    public func waitForEntry(where matches: @escaping @Sendable (LogEntry) -> Bool) async -> LogEntry? {
        let id = state.withLock { state in
            state.lastWaiterID += 1
            return state.lastWaiterID
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<LogEntry?, Never>) in
                let found: LogEntry?? = state.withLock { state in
                    if Task.isCancelled { return .some(nil) }
                    if let kept = state.ring.elements.first(where: matches) { return .some(kept) }
                    state.waiters[id] = Waiter(matches: matches, continuation: continuation)
                    return .none
                }
                if let found {
                    continuation.resume(returning: found)
                }
            }
        } onCancel: {
            state.withLock { $0.waiters.removeValue(forKey: id) }?.continuation.resume(returning: nil)
        }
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
