import Synchronization

/// Time measured from a start on an injected clock, so timeouts can be armed, compared and awaited without knowing
/// the clock's type.
struct Timeline: Sendable {
    private let elapsed: @Sendable () -> Duration
    private let sleeper: @Sendable (Duration) async throws -> Void

    /// A timeline that starts now on `clock`.
    init<C: Clock>(_ clock: C) where C.Duration == Swift.Duration {
        let start = clock.now
        elapsed = { start.duration(to: clock.now) }
        sleeper = { mark in
            try await clock.sleep(until: start.advanced(by: mark), tolerance: nil)
        }
    }

    /// The time since the start.
    var now: Duration {
        elapsed()
    }

    /// Waits until `mark`, a time since the start; a mark already passed ends the wait at once.
    ///
    /// - Throws: `CancellationError` when the waiting task is cancelled.
    func sleep(until mark: Duration) async throws {
        try await sleeper(mark)
    }
}

/// Runs jobs one at a time, in the order they were added, each to its end before the next starts.
///
/// It keeps what the center asks of the system and of the media engine in the order things happened, though each
/// job is asynchronous: a hold and the resume after it never swap.
final class SerialQueue: Sendable {
    typealias Job = @Sendable () async -> Void

    private let continuation: AsyncStream<Job>.Continuation

    init() {
        let (jobs, continuation) = AsyncStream.makeStream(of: Job.self)
        self.continuation = continuation
        Task {
            for await job in jobs {
                await job()
            }
        }
    }

    deinit {
        continuation.finish()
    }

    /// Adds a job after those waiting.
    func enqueue(_ job: @escaping Job) {
        continuation.yield(job)
    }

    /// Adds a job after those waiting, and waits for its result.
    func run<Value: Sendable>(_ job: @escaping @Sendable () async -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            enqueue {
                continuation.resume(returning: await job())
            }
        }
    }

    /// Waits until every job added so far has run.
    func waitUntilIdle() async {
        await run {}
    }
}

/// A gate that jobs wait at until it opens once, for good.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// Opens the gate, letting every waiting job and every later one through.
    func open() {
        let waiters = state.withLock { state in
            state.isOpen = true
            defer { state.waiters = [] }
            return state.waiters
        }
        waiters.forEach { $0.resume() }
    }

    /// Waits until the gate is open; returns at once when it is.
    func wait() async {
        await withCheckedContinuation { continuation in
            let isOpen = state.withLock { state in
                if !state.isOpen {
                    state.waiters.append(continuation)
                }
                return state.isOpen
            }
            if isOpen {
                continuation.resume()
            }
        }
    }
}
