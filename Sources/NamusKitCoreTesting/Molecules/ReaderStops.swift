import Dispatch
import Synchronization

/// Whether a reader of `stream` can stop while a value is handed to it: the check for a type that hands values to the
/// streams it makes. One that hands them over under the lock its streams' ends take too keeps a reader that stops just
/// then, as when a view goes away, waiting on that lock, while the thread handing the value over waits on the reader.
///
/// The reader takes what `stream` holds now and waits for more. Then `handOut` hands it a value, and as that value
/// wakes the reader, inside whatever handed it over, the reader stops from another thread. Where the value goes out
/// after the lock, the stop ends at once, and the check returns true; where it goes out under the lock, the stop waits
/// until the check gives up, after 10 seconds, and it returns false.
///
/// ```swift
/// let broadcast = StateBroadcast(0)
/// #expect(await readerStops(reading: broadcast.makeStream()) { broadcast.publish(1) })
/// ```
///
/// - Parameters:
///   - isolation: Where `handOut` runs: the caller's actor, by default.
///   - stream: A stream from the type under test, made for the check alone.
///   - handOut: Hands the stream a value: at once, as setting a state or reporting an event does, or soon after, from
///     a task it starts or wakes.
/// - Returns: Whether the reader stopped within 10 seconds while the value was handed to it; false too when no value
///   reached it before the waiting task was cancelled.
package func readerStops<Element: Sendable>(
    isolation: isolated (any Actor)? = #isolation,
    reading stream: AsyncStream<Element>,
    whileHandedAValueBy handOut: () -> Void
) async -> Bool {
    let executor = HookedExecutor()
    var jobsRun = executor.jobsRun.makeAsyncIterator()
    let reader = Task(executorPreference: executor) {
        for await _ in stream {}
    }
    // The reader has taken what the stream holds, and waits for more.
    _ = await jobsRun.next()
    let outcome = StopOutcome()
    executor.onNextJob {
        // The value is on its way to the waiting reader, which stops from elsewhere.
        let stopped = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            reader.cancel()
            stopped.signal()
        }
        outcome.record(stopped.wait(timeout: .now() + .seconds(10)) == .success)
    }
    handOut()
    await withTaskCancellationHandler {
        await reader.value
    } onCancel: {
        reader.cancel()
    }
    return outcome.stoppedInTime
}

/// Whether the reader stopped in time, as the hook found it; false until the hook has run.
private final class StopOutcome: Sendable {
    private let stopped = Mutex(false)

    var stoppedInTime: Bool {
        stopped.withLock { $0 }
    }

    func record(_ inTime: Bool) {
        stopped.withLock { $0 = inTime }
    }
}

/// Runs the tasks that prefer it on a queue of its own, and runs an action as the next job is handed to it, before
/// that job runs: as a waiting task is resumed, inside whatever resumed it.
private final class HookedExecutor: TaskExecutor {
    /// One element each time a job has run as far as it goes: its task has finished, or waits.
    let jobsRun: AsyncStream<Void>
    private let jobRan: AsyncStream<Void>.Continuation
    private let queue = DispatchQueue(label: "HookedExecutor")
    private let nextAction = Mutex<(@Sendable () -> Void)?>(nil)

    init() {
        (jobsRun, jobRan) = AsyncStream.makeStream(of: Void.self)
    }

    /// Runs `action` once, as the next job is handed over.
    func onNextJob(_ action: @escaping @Sendable () -> Void) {
        nextAction.withLock { $0 = action }
    }

    func enqueue(_ job: consuming ExecutorJob) {
        let action = nextAction.withLock { action in
            defer { action = nil }
            return action
        }
        action?()
        let job = UnownedJob(job)
        queue.async { [self] in
            job.runSynchronously(on: asUnownedTaskExecutor())
            jobRan.yield()
        }
    }
}
