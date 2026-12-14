import NamusKitCore
import Synchronization

/// Work held to a time limit on the app's clock, for work outside the app, such as a capability or a source's reload,
/// that may never return.
///
/// The caller gets the work's result when it ends within the limit, and ``Passed`` once the limit has passed; either
/// way the other side is cancelled. Work given no limit is waited for however long it takes, and only cancelling the
/// caller ends that wait early. The work runs in a task of its own, so a call that ignores cancellation can't keep
/// its caller waiting: it's left to end on its own, and what it gives then goes to `onLateEnd`, so the caller can
/// free what the work still held and note that it ended late. Cancelling the caller ends the wait at once with
/// `CancellationError`, cancels the work, and hands a late end to `onLateEnd` the same way. The race is decided in one
/// place, so `onLateEnd` runs exactly when the caller stopped waiting before the work ended, and then once, told
/// which ``Ending`` stopped the wait: work that outlived its limit is a problem, and work that outlived its cancelled
/// caller, as when a person leaves the screen, isn't.
///
/// It's pure scheduling: what calls it logs what it decides.
enum Deadline {
    /// The limit passed before the work ended.
    struct Passed: Error, Equatable {}

    /// Why the caller stopped waiting before the work ended.
    enum Ending: Equatable, Sendable {
        /// The limit passed: the caller got ``Passed``.
        case timedOut
        /// The caller was cancelled: it got `CancellationError`, and no limit passed.
        case cancelled
    }

    /// The result of `work`, unless `limit` passes first on `stopwatch`.
    ///
    /// - Parameters:
    ///   - limit: How long the caller waits; nil to wait for the work however long it takes, so only cancelling the
    ///     caller ends the wait early.
    ///   - onLateEnd: Takes how the work ended, when it ended after the caller stopped waiting, and why the caller
    ///     stopped.
    /// - Throws: ``Passed`` once the limit has passed, `CancellationError` when the caller is cancelled, and otherwise
    ///   what `work` throws.
    static func run<Output: Sendable>(
        within limit: Duration?,
        on stopwatch: Stopwatch,
        onLateEnd: @escaping @Sendable (Result<Output, any Error>, Ending) -> Void = { _, _ in },
        _ work: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        let deadline = limit.map { stopwatch.elapsed + $0 }
        let outcome = Outcome<Output>()
        let worker = Task {
            let result: Result<Output, any Error>
            do {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            if let ending = outcome.finish(with: result) { onLateEnd(result, ending) }
        }
        let timer = deadline.map { deadline in
            Task {
                guard (try? await stopwatch.sleep(until: deadline)) != nil, outcome.stopWaiting(.timedOut) else {
                    return
                }
                worker.cancel()
            }
        }
        defer { timer?.cancel() }
        return try await withTaskCancellationHandler {
            try await outcome.value()
        } onCancel: {
            if outcome.stopWaiting(.cancelled) { worker.cancel() }
        }
    }
}

/// The one place a ``Deadline`` race is decided: the work's result or the first ending resolves it, the waiter gets
/// what resolved it, and work that ends after learns which ending won.
private final class Outcome<Output: Sendable>: Sendable {
    private struct State {
        var result: Result<Output, any Error>?
        /// Why the caller stopped waiting; nil while it waits, and when the work ended first.
        var ending: Deadline.Ending?
        var waiter: CheckedContinuation<Output, any Error>?
    }

    private let state = Mutex(State())

    /// Resolves the race with the work's `result` unless the caller stopped waiting first. Returns why it stopped
    /// then, the work's end being late; nil when this call resolved the race.
    func finish(with result: Result<Output, any Error>) -> Deadline.Ending? {
        let (ending, waiter) = state.withLock { state -> (Deadline.Ending?, CheckedContinuation<Output, any Error>?) in
            guard state.result == nil else { return (state.ending, nil) }
            state.result = result
            defer { state.waiter = nil }
            return (nil, state.waiter)
        }
        waiter?.resume(with: result)
        return ending
    }

    /// Stops the wait for `ending` unless the race is already resolved: the waiter gets ``Deadline/Passed`` for
    /// `timedOut` and `CancellationError` for `cancelled`. Returns whether this call resolved it.
    func stopWaiting(_ ending: Deadline.Ending) -> Bool {
        let result: Result<Output, any Error> = switch ending {
        case .timedOut: .failure(Deadline.Passed())
        case .cancelled: .failure(CancellationError())
        }
        let (resolved, waiter) = state.withLock { state -> (Bool, CheckedContinuation<Output, any Error>?) in
            guard state.result == nil else { return (false, nil) }
            state.result = result
            state.ending = ending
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
