/// The readers of a value that changes, such as the entitlements or the storefront: each reads its own stream, which
/// starts with the value now, when there is one.
///
/// A reader that falls behind gets only the newest value, unless the readers keep every value, as the readers of a
/// marketplace's purchases must. The owner keeps it in its isolated state, and removes a reader when that reader's
/// stream ends.
struct Readers<Value: Sendable>: Sendable {
    private let keepsEveryValue: Bool
    private var continuations: [Int: AsyncStream<Value>.Continuation] = [:]
    private var lastID = 0

    /// Creates the readers of a value, none yet.
    ///
    /// - Parameter keepingEveryValue: Whether a reader that falls behind gets every value it missed, rather than
    ///   only the newest.
    init(keepingEveryValue: Bool = false) {
        keepsEveryValue = keepingEveryValue
    }

    /// How many readers are reading now.
    var count: Int { continuations.count }

    /// A new reader's stream, which starts with `current` when there is one.
    ///
    /// - Parameters:
    ///   - current: The value now, if it's known.
    ///   - onEnd: Called with the reader's number when its stream ends, for the owner to remove it.
    mutating func add(
        startingWith current: Value?,
        onEnd: @escaping @Sendable (_ reader: Int) -> Void
    ) -> AsyncStream<Value> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: Value.self,
            bufferingPolicy: keepsEveryValue ? .unbounded : .bufferingNewest(1)
        )
        lastID += 1
        let reader = lastID
        continuations[reader] = continuation
        continuation.onTermination = { _ in onEnd(reader) }
        if let current {
            continuation.yield(current)
        }
        return stream
    }

    /// Sends a new value to every reader.
    func send(_ value: Value) {
        for continuation in continuations.values {
            continuation.yield(value)
        }
    }

    /// Forgets a reader whose stream ended.
    mutating func remove(_ reader: Int) {
        continuations[reader] = nil
    }

    /// Ends every reader's stream.
    func finish() {
        for continuation in continuations.values {
            continuation.finish()
        }
    }
}
