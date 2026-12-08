import Synchronization

/// The text of a response, as the model writes it.
///
/// Each element is the whole response so far, so a view can simply show the latest one; the last element is the
/// complete response. A reader that falls behind skips to the newest snapshot, and loses nothing by it.
///
/// ```swift
/// for try await text in session.streamResponse(to: prompt) {
///     reply = text
/// }
/// ```
///
/// The model starts writing when a task first reads the stream. Iterating throws an ``AIError``. When a task reading
/// the stream is cancelled, the model stops, and iteration throws ``AIError/cancelled`` once it has, so a cut-off
/// response is never mistaken for a finished one, and the session is free for the next prompt. The model also stops
/// when nothing can read the stream any more.
///
/// A stream is one response. Reading it again, or from several tasks at once, gives the same response from its
/// newest snapshot on, and never asks the model again. So cancelling any task that reads it stops the response for
/// every reader.
public struct TextStream: AsyncSequence, Sendable {
    /// The whole response so far.
    public typealias Element = String
    /// The error iteration throws.
    public typealias Failure = AIError

    private let handle: Handle

    /// A stream of the snapshots `write` yields.
    ///
    /// Use it to write a ``ModelSession`` of your own. The stream runs `write` once, in a task of its own, when a task
    /// first reads it. Call `yield` with each snapshot, the whole response so far, and return once the response is
    /// complete. An ``AIError`` that `write` throws reaches readers as it is, a `CancellationError` as
    /// ``AIError/cancelled``, and any other error as ``AIError/generationFailed``. When the response stops early,
    /// because a reading task was cancelled or nothing can read the stream any more, the task running `write` is
    /// cancelled, so return or throw when it is.
    ///
    /// ```swift
    /// TextStream { yield in
    ///     var text = ""
    ///     for try await piece in service.pieces(answering: prompt) {
    ///         text += piece
    ///         yield(text)
    ///     }
    /// }
    /// ```
    ///
    /// - Parameter write: Writes the response, calling `yield` with each snapshot.
    public init(_ write: @escaping @Sendable (_ yield: @escaping @Sendable (String) -> Void) async throws -> Void) {
        handle = Handle(storage: Storage(write: write))
    }

    /// Makes the iterator a `for try await` loop uses.
    public func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(handle: handle)
    }

    /// Waits for the model to finish and returns the complete response, or an empty string if it wrote nothing.
    public func collect() async throws(AIError) -> String {
        var response = ""
        for try await snapshot in self {
            response = snapshot
        }
        return response
    }

    /// Gives a response's snapshots one at a time: each one newer than the last it gave.
    public struct AsyncIterator: AsyncIteratorProtocol {
        private let handle: Handle
        private var version = 0

        fileprivate init(handle: Handle) {
            self.handle = handle
        }

        /// The next snapshot, or nil once the response is complete.
        public mutating func next() async throws(AIError) -> String? {
            try await next(isolation: nil)
        }

        /// The next snapshot, or nil once the response is complete, staying on `actor` while it waits.
        public mutating func next(isolation actor: isolated (any Actor)?) async throws(AIError) -> String? {
            let storage = handle.storage
            while true {
                if Task.isCancelled {
                    await storage.stop()
                    throw .cancelled
                }
                switch storage.read(after: version) {
                case .snapshot(let snapshot, let snapshotVersion):
                    version = snapshotVersion
                    return snapshot
                case .finished:
                    return nil
                case .failed(.cancelled):
                    await storage.stop()
                    throw .cancelled
                case .failed(let error):
                    throw error
                case .pending:
                    await storage.waitForChange(after: version)
                }
            }
        }
    }
}

extension TextStream {
    /// Keeps a response going while a stream or an iterator can still read it, and stops it once nothing can.
    fileprivate final class Handle: Sendable {
        let storage: Storage

        init(storage: Storage) {
            self.storage = storage
        }

        deinit {
            storage.cancel()
        }
    }

    /// One response: its writer, its newest snapshot, how it ended, and the readers waiting for it to change.
    fileprivate final class Storage: Sendable {
        /// What a reader gets next.
        enum Read {
            /// A snapshot newer than the reader's, and its version.
            case snapshot(String, version: Int)
            /// The response is complete, and the reader has its last snapshot.
            case finished
            /// The response failed, or stopped early with ``AIError/cancelled``.
            case failed(AIError)
            /// Nothing new yet.
            case pending
        }

        private enum Outcome: Equatable {
            case finished
            case failed(AIError)
        }

        private struct State {
            var snapshot = ""
            var version = 0
            var outcome: Outcome?
            var writer: Task<Void, Never>?
            var waiters: [CheckedContinuation<Void, Never>] = []

            mutating func takeWaiters() -> [CheckedContinuation<Void, Never>] {
                defer {
                    waiters = []
                }
                return waiters
            }
        }

        private let write: @Sendable (_ yield: @escaping @Sendable (String) -> Void) async throws -> Void
        private let state = Mutex(State())

        init(write: @escaping @Sendable (_ yield: @escaping @Sendable (String) -> Void) async throws -> Void) {
            self.write = write
        }

        /// What a reader that has seen `version` gets next. The first read starts the writer.
        func read(after version: Int) -> Read {
            state.withLock { state in
                if state.version > version {
                    return .snapshot(state.snapshot, version: state.version)
                }
                switch state.outcome {
                case .finished:
                    return .finished
                case .failed(let error):
                    return .failed(error)
                case nil:
                    if state.writer == nil {
                        state.writer = startWriting()
                    }
                    return .pending
                }
            }
        }

        /// Returns once there's a snapshot newer than `version` or the response has ended, or once the waiting task is
        /// cancelled, which stops the response.
        func waitForChange(after version: Int, isolation: isolated (any Actor)? = #isolation) async {
            await withTaskCancellationHandler {
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    let hasChanged = state.withLock { state in
                        guard state.version == version, state.outcome == nil else {
                            return true
                        }
                        state.waiters.append(continuation)
                        return false
                    }
                    if hasChanged {
                        continuation.resume()
                    }
                }
            } onCancel: {
                cancel()
            }
        }

        /// Stops the response, if it hasn't ended, and returns once its writer has.
        func stop() async {
            if let writer = cancel() {
                await writer.value
            }
        }

        /// Stops the response, if it hasn't ended: readers get ``AIError/cancelled`` from now on, and the writer's task
        /// is cancelled.
        ///
        /// - Returns: The writer's task, if it started.
        @discardableResult
        func cancel() -> Task<Void, Never>? {
            let (writer, waiters) = state.withLock { state in
                if state.outcome == nil {
                    state.outcome = .failed(.cancelled)
                }
                return (state.writer, state.takeWaiters())
            }
            writer?.cancel()
            Self.resume(waiters)
            return writer
        }

        private func startWriting() -> Task<Void, Never> {
            Task {
                do {
                    try await write { snapshot in
                        self.publish(snapshot)
                    }
                    end(with: nil)
                } catch {
                    end(with: AIError(converting: error))
                }
            }
        }

        private func publish(_ snapshot: String) {
            let waiters = state.withLock { state in
                guard state.outcome == nil else {
                    return [CheckedContinuation<Void, Never>]()
                }
                state.snapshot = snapshot
                state.version += 1
                return state.takeWaiters()
            }
            Self.resume(waiters)
        }

        private func end(with error: AIError?) {
            let waiters = state.withLock { state in
                guard state.outcome == nil else {
                    return [CheckedContinuation<Void, Never>]()
                }
                state.outcome = error.map(Outcome.failed) ?? .finished
                return state.takeWaiters()
            }
            Self.resume(waiters)
        }

        private static func resume(_ waiters: [CheckedContinuation<Void, Never>]) {
            for waiter in waiters {
                waiter.resume()
            }
        }
    }
}
