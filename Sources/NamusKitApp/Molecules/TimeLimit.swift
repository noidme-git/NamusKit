import NamusKitCore
import Synchronization

/// Runs a piece of work against a time limit on the app's clock, and returns as soon as the work ends, the limit
/// passes, or the caller is cancelled, whichever comes first.
///
/// The work runs in a task of its own, cancelled when it loses, and the caller never waits for it to notice: a module
/// that ignores cancellation can't hold up start-up or shutdown.
struct TimeLimit: Sendable {
    /// How a piece of work ended.
    enum Outcome: Sendable {
        /// It ended in time.
        case finished
        /// It threw in time.
        case threw(any Error)
        /// The limit passed first; the work was cancelled.
        case timedOut
        /// The caller was cancelled first; the work was cancelled.
        case cancelled
    }

    let stopwatch: Stopwatch

    /// Runs `work`, giving it until `limit` has passed on the stopwatch.
    func run(within limit: Duration, _ work: @escaping @Sendable () async throws -> Void) async -> Outcome {
        let race = Race()
        let deadline = stopwatch.elapsed + limit
        let stopwatch = stopwatch
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                race.begin(continuation)
                race.add(Task {
                    do {
                        try await work()
                        race.finish(.finished)
                    } catch {
                        race.finish(.threw(error))
                    }
                })
                race.add(Task {
                    do {
                        try await stopwatch.sleep(until: deadline)
                        race.finish(.timedOut)
                    } catch {
                        // Cancelled: the work ended first, or the caller was cancelled.
                    }
                })
            }
        } onCancel: {
            race.finish(.cancelled)
        }
    }
}

/// The first of the work, the timer and the caller's cancellation to end: it resumes the caller once, and cancels the
/// tasks still running.
private final class Race: Sendable {
    private typealias Waiter = CheckedContinuation<TimeLimit.Outcome, Never>

    private struct State {
        var continuation: Waiter?
        var outcome: TimeLimit.Outcome?
        var tasks: [Task<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// Waits on `continuation`, or resumes it at once when the race already ended, as when the caller was cancelled
    /// before it began.
    func begin(_ continuation: CheckedContinuation<TimeLimit.Outcome, Never>) {
        let outcome = state.withLock { state -> TimeLimit.Outcome? in
            if let outcome = state.outcome {
                return outcome
            }
            state.continuation = continuation
            return nil
        }
        if let outcome {
            continuation.resume(returning: outcome)
        }
    }

    /// Keeps a running task to cancel when the race ends, or cancels it at once when it already has.
    func add(_ task: Task<Void, Never>) {
        let hasEnded = state.withLock { state in
            if state.outcome != nil {
                return true
            }
            state.tasks.append(task)
            return false
        }
        if hasEnded {
            task.cancel()
        }
    }

    /// Ends the race with `outcome`, unless it has already ended.
    func finish(_ outcome: TimeLimit.Outcome) {
        let (continuation, tasks) = state.withLock { state -> (Waiter?, [Task<Void, Never>]) in
            guard state.outcome == nil else { return (nil, []) }
            state.outcome = outcome
            defer {
                state.continuation = nil
                state.tasks = []
            }
            return (state.continuation, state.tasks)
        }
        tasks.forEach { $0.cancel() }
        continuation?.resume(returning: outcome)
    }
}
