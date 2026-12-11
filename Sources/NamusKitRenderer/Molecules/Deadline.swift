import NamusKitCore
import Synchronization

/// Work held to a time limit on the app's clock, for work outside the app, such as a capability or a source's reload,
/// that may never return.
///
/// The caller gets the work's result when it ends within the limit, and ``Passed`` once the limit has passed; either
/// way the other side is cancelled. The work runs in a task of its own, so a call that ignores cancellation can't keep
/// its caller waiting: it's left to end on its own, and what it gives then goes to `onLateEnd`, so the caller can
/// free what the work still held and note that it ended late. Cancelling the caller ends the wait at once with
/// `CancellationError`, cancels the work, and hands a late end to `onLateEnd` the same way. The race is decided in one
/// place, so `onLateEnd` runs exactly when the caller stopped waiting before the work ended, and then once.
///
/// It's pure scheduling: what calls it logs what it decides.
enum Deadline {
    /// The limit passed before the work ended.
    struct Passed: Error, Equatable {}

    /// The result of `work`, unless `limit` passes first on `stopwatch`.
    ///
    /// - Parameter onLateEnd: Takes how the work ended, when it ended after the caller stopped waiting.
    /// - Throws: ``Passed`` once the limit has passed, `CancellationError` when the caller is cancelled, and otherwise
    ///   what `work` throws.
    static func run<Output: Sendable>(
        within limit: Duration,
        on stopwatch: Stopwatch,
        onLateEnd: @escaping @Sendable (Result<Output, any Error>) -> Void = { _ in },
        _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        let deadline = stopwatch.elapsed + limit
        let outcome = Outcome<Output>()
        let worker = Task {
            let result: Result<Output, any Error>
            do {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            if !outcome.resolve(result) { onLateEnd(result) }
        }
        let timer = Task {
            guard (try? await stopwatch.sleep(until: deadline)) != nil, outcome.resolve(.failure(Passed())) else {
                return
            }
            worker.cancel()
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler {
            try await outcome.value()
        } onCancel: {
            if outcome.resolve(.failure(CancellationError())) { worker.cancel() }
        }
    }
}

/// The one place a ``Deadline`` race is decided: the first result resolves it, and the waiter gets that one.
private final class Outcome<Output: Sendable>: Sendable {
    private struct State {
        var result: Result<Output, any Error>?
        var waiter: CheckedContinuation<Output, any Error>?
    }

    private let state = Mutex(State())

    /// Resolves the race with `result` unless it's already resolved. Returns whether this call resolved it.
    func resolve(_ result: Result<Output, any Error>) -> Bool {
        let (resolved, waiter) = state.withLock { state -> (Bool, CheckedContinuation<Output, any Error>?) in
            guard state.result == nil else { return (false, nil) }
            state.result = result
            defer { state.waiter = nil }
            return (true, state.waiter)
        }
        waiter?.resume(with: result)
        return resolved
    }

    /// The result the race was resolved with, once it is.
    func value() async throws -> Output {
        try await withCheckedThrowingContinuation { continuation in
            let resolved = state.withLock { state -> Result<Output, any Error>? in
                guard let result = state.result else {
                    state.waiter = continuation
                    return nil
                }
                return result
            }
            if let resolved { continuation.resume(with: resolved) }
        }
    }
}
