import Synchronization

/// Work held to a time limit on an injected clock, for work that may never return, such as a call to a server, to a
/// system service or to code an app passed in.
///
/// The caller gets the work's result when it ends within the limit. When the limit passes first, or the calling task
/// is cancelled first, the caller stops waiting at once, throws the error it asked for that ``Ending``, and the work is
/// cancelled. Work given no limit is waited for however long it takes, so only cancelling the caller ends that wait
/// early; a limit of no time, or less, has passed already.
///
/// The work runs in a task of its own, so work that ignores its cancellation can't keep its caller waiting: it's left
/// to end on its own, and how it ends then goes to `onLateEnd`, with the ``Ending`` that stopped the wait. The caller
/// can free what the work still holds, such as a connection that opened too late, and tell work that outlived its
/// limit, a problem, from work that outlived a cancelled caller, as when a person leaves a screen, which isn't. The
/// race is decided in one place, so `onLateEnd` runs exactly when the caller stopped waiting before the work ended,
/// and then once.
///
/// ```swift
/// let profile = try await Deadline.run(within: .seconds(10), on: stopwatch, orThrow: ProfileError.init) {
///     () async throws(ProfileError) in try await server.profile()
/// }
/// ```
///
/// It's pure scheduling and doesn't log: the caller logs what it decides, from what it throws and from what it's handed
/// by `onLateEnd`.
public enum Deadline {
    /// Why the caller stopped waiting before the work ended.
    public enum Ending: Error, Sendable, Hashable {
        /// The limit passed.
        case timedOut
        /// The calling task was cancelled before the limit passed.
        case cancelled
    }

    /// The result of `work`, unless `limit` passes on `stopwatch`, or the calling task is cancelled, first.
    ///
    /// - Parameters:
    ///   - limit: How long the caller waits, from this call; nil to wait for the work however long it takes.
    ///   - stopwatch: The clock the limit is timed on.
    ///   - stop: The error the call throws when it stops waiting, made from why it stopped. Pass `{ $0 }` to throw the
    ///     ``Ending`` itself.
    ///   - onLateEnd: Takes how the work ended, when it ended after the caller stopped waiting, and why the caller
    ///     stopped. It runs on the work's task.
    ///   - work: The work, cancelled once the caller stops waiting.
    /// - Returns: What `work` returned.
    /// - Throws: What `stop` makes once the limit passes or the calling task is cancelled, and otherwise what `work`
    ///   throws.
    public static func run<Output: Sendable, Failure: Error>(
        within limit: Duration?,
        on stopwatch: Stopwatch,
        orThrow stop: @escaping @Sendable (Ending) -> Failure,
        onLateEnd: @escaping @Sendable (Result<Output, Failure>, Ending) -> Void = { _, _ in },
        _ work: @escaping @Sendable () async throws(Failure) -> Output
    ) async throws(Failure) -> Output {
        // The limit counts from the call, however late the timer's task starts.
        let deadline = limit.map { stopwatch.elapsed + $0 }
        let race = Race<Output, Failure>()
        let worker = Task {
            let result: Result<Output, Failure>
            do throws(Failure) {
                result = .success(try await work())
            } catch {
                result = .failure(error)
            }
            if let ending = race.finish(with: result) { onLateEnd(result, ending) }
        }
        let timer = deadline.map { deadline in
            Task {
                guard (try? await stopwatch.sleep(until: deadline)) != nil,
                      race.stopWaiting(for: .timedOut, throwing: stop(.timedOut)) else { return }
                worker.cancel()
            }
        }
        defer { timer?.cancel() }
        let result = await withTaskCancellationHandler {
            await race.result()
        } onCancel: {
            if race.stopWaiting(for: .cancelled, throwing: stop(.cancelled)) { worker.cancel() }
        }
        return try result.get()
    }
}

/// The one place a ``Deadline`` race is decided: the work's result or the first ending resolves it, the waiter gets
/// what resolved it, and work that ends after learns which ending won.
private final class Race<Output: Sendable, Failure: Error>: Sendable {
    private typealias Waiter = CheckedContinuation<Result<Output, Failure>, Never>

    private struct State {
        var result: Result<Output, Failure>?
        /// Why the caller stopped waiting; nil while it waits, and when the work ended first.
        var ending: Deadline.Ending?
        var waiter: Waiter?
    }

    private let state = Mutex(State())

    /// Resolves the race with the work's `result` unless the caller stopped waiting first. Returns why it stopped
    /// then, the work's end being late; nil when this call resolved the race.
    func finish(with result: Result<Output, Failure>) -> Deadline.Ending? {
        let (ending, waiter) = state.withLock { state -> (Deadline.Ending?, Waiter?) in
            guard state.result == nil else { return (state.ending, nil) }
            state.result = result
            defer { state.waiter = nil }
            return (nil, state.waiter)
        }
        waiter?.resume(returning: result)
        return ending
    }

    /// Stops the wait for `ending`, with `failure` for the waiter, unless the race is already resolved. Returns
    /// whether this call resolved it.
    func stopWaiting(for ending: Deadline.Ending, throwing failure: Failure) -> Bool {
        let result = Result<Output, Failure>.failure(failure)
        let (resolved, waiter) = state.withLock { state -> (Bool, Waiter?) in
            guard state.result == nil else { return (false, nil) }
            state.result = result
            state.ending = ending
            defer { state.waiter = nil }
            return (true, state.waiter)
        }
        waiter?.resume(returning: result)
        return resolved
    }

    /// The result the race was resolved with, once it is.
    func result() async -> Result<Output, Failure> {
        await withCheckedContinuation { continuation in
            let resolved = state.withLock { state -> Result<Output, Failure>? in
                guard let result = state.result else {
                    state.waiter = continuation
                    return nil
                }
                return result
            }
            if let resolved { continuation.resume(returning: resolved) }
        }
    }
}
