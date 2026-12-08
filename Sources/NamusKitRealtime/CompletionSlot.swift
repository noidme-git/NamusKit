import Synchronization

/// Hands one result to the task waiting for it: from a completion handler, from another task, or from the waiting
/// task's own cancellation, whichever comes first. Later results are ignored, so a completion handler that fires
/// after a cancellation, or twice, can't resume the waiting task again.
final class CompletionSlot<Value: Sendable>: Sendable {
    private typealias Waiter = CheckedContinuation<Result<Value, RealtimeError>, Never>

    private enum State {
        /// Nothing has come, and nobody waits yet.
        case empty
        /// A task waits for the result.
        case waiting(Waiter)
        /// The result came before anybody waited.
        case resolved(Result<Value, RealtimeError>)
        /// The result was handed over.
        case finished
    }

    private let state = Mutex(State.empty)

    /// Waits for the result, and returns it or throws it.
    ///
    /// - Throws: The error the slot was resolved with, or ``RealtimeError/cancelled`` when the waiting task is
    ///   cancelled first.
    func value() async throws(RealtimeError) -> Value {
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (waiter: Waiter) in
                let ready: Result<Value, RealtimeError>? = state.withLock { state in
                    switch state {
                    case .empty:
                        state = .waiting(waiter)
                        return nil
                    case .resolved(let result):
                        state = .finished
                        return result
                    case .waiting, .finished:
                        // A slot is waited on once; a second wait gets nothing to wait for.
                        return .failure(.cancelled)
                    }
                }
                if let ready {
                    waiter.resume(returning: ready)
                }
            }
        } onCancel: {
            resolve(.failure(.cancelled))
        }
        return try result.get()
    }

    /// Hands over `result`, unless a result or a cancellation came first.
    ///
    /// - Returns: Whether `result` was taken.
    @discardableResult
    func resolve(_ result: Result<Value, RealtimeError>) -> Bool {
        let (waiter, isTaken): (Waiter?, Bool) = state.withLock { state in
            switch state {
            case .empty:
                state = .resolved(result)
                return (nil, true)
            case .waiting(let waiter):
                state = .finished
                return (waiter, true)
            case .resolved, .finished:
                return (nil, false)
            }
        }
        waiter?.resume(returning: result)
        return isTaken
    }

    /// Whether a task waits for the result now.
    var isWaiting: Bool {
        state.withLock { state in
            if case .waiting = state { true } else { false }
        }
    }

    /// Whether the slot still takes a result: nothing, not even a cancellation, has resolved it.
    var isOpen: Bool {
        state.withLock { state in
            switch state {
            case .empty, .waiting:
                true
            case .resolved, .finished:
                false
            }
        }
    }
}
