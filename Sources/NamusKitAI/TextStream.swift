/// The text of a response, as the model writes it.
///
/// Each element is the whole response so far, so a view can simply show the latest one; the last element is the
/// complete response. A reader that falls behind may skip snapshots, and loses nothing by it.
///
/// ```swift
/// for try await text in session.streamResponse(to: prompt) {
///     reply = text
/// }
/// ```
///
/// Iterating throws an ``AIError``. When the task that iterates is cancelled, the model stops and iteration throws
/// ``AIError/cancelled``, so a cut-off response is never mistaken for a finished one.
public struct TextStream: AsyncSequence, Sendable {
    /// The whole response so far.
    public typealias Element = String
    /// The error iteration throws.
    public typealias Failure = AIError

    private let base: AsyncThrowingStream<String, any Error>

    /// A stream of the snapshots `base` yields.
    ///
    /// Use it to write a ``ModelSession`` of your own. Each element `base` yields must be the whole response so far.
    /// An error it throws that isn't an ``AIError`` reaches the caller as ``AIError/generationFailed``, and a
    /// `CancellationError` as ``AIError/cancelled``.
    public init(_ base: AsyncThrowingStream<String, any Error>) {
        self.base = base
    }

    /// Makes the iterator a `for try await` loop uses.
    public func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(base: base.makeAsyncIterator())
    }

    /// Waits for the model to finish and returns the complete response, or an empty string if it wrote nothing.
    public func collect() async throws(AIError) -> String {
        var response = ""
        for try await snapshot in self {
            response = snapshot
        }
        return response
    }

    /// Gives a response's snapshots one at a time.
    public struct AsyncIterator: AsyncIteratorProtocol {
        private var base: AsyncThrowingStream<String, any Error>.AsyncIterator

        fileprivate init(base: AsyncThrowingStream<String, any Error>.AsyncIterator) {
            self.base = base
        }

        /// The next snapshot, or nil once the response is complete.
        public mutating func next() async throws(AIError) -> String? {
            try await next(isolation: nil)
        }

        /// The next snapshot, or nil once the response is complete, staying on `actor` while it waits.
        public mutating func next(isolation actor: isolated (any Actor)?) async throws(AIError) -> String? {
            let snapshot: String?
            do {
                snapshot = try await base.next(isolation: actor)
            } catch {
                throw AIError(converting: error)
            }
            if snapshot == nil, Task.isCancelled {
                throw .cancelled
            }
            return snapshot
        }
    }
}
