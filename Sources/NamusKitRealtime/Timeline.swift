/// An injected clock seen as time since a start, so that its moments can be stored and compared as plain durations
/// whatever the clock's own `Instant` type is.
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

    /// Waits for `duration`.
    ///
    /// - Throws: `CancellationError` when the waiting task is cancelled.
    func sleep(for duration: Duration) async throws {
        try await sleep(until: now + duration)
    }
}
