/// A stopwatch on an injected clock: it starts when it's made and reads the time since then as a plain `Duration`.
///
/// Code that takes `some Clock<Duration>` can't keep the clock's moments in a stored property or compare moments from
/// different places without knowing the clock's `Instant` type. A stopwatch erases that type: every moment becomes the
/// time since the stopwatch started, which can be stored, added to and compared like any other duration, and waited
/// for on the same clock.
///
/// It's how every kit keeps the clock it's given, even one that only waits on it, so a clock is read and waited on in
/// this one place.
///
/// ```swift
/// let stopwatch = Stopwatch(clock)
/// let deadline = stopwatch.elapsed + .seconds(10)
/// try await stopwatch.sleep(until: deadline)
/// ```
///
/// Copies read the same time: they share the clock and the moment the first one started. A stopwatch never stops or
/// resets; make a new one to measure from another moment.
public struct Stopwatch: Sendable {
    private let read: @Sendable () -> Duration
    private let wait: @Sendable (Duration) async throws -> Void

    /// Creates a stopwatch that starts now on `clock`.
    ///
    /// - Parameter clock: The clock it reads and sleeps on. Tests pass one they move by hand.
    public init(_ clock: some Clock<Duration>) {
        let start = clock.now
        read = { start.duration(to: clock.now) }
        wait = { reading in
            try await clock.sleep(until: start.advanced(by: reading), tolerance: nil)
        }
    }

    /// The time since the stopwatch started.
    public var elapsed: Duration {
        read()
    }

    /// Waits until the stopwatch reads `reading`, a time since it started. A reading already passed ends the wait at
    /// once.
    ///
    /// - Throws: `CancellationError` when the waiting task is cancelled.
    public func sleep(until reading: Duration) async throws {
        try await wait(reading)
    }

    /// Waits for `duration`, measured from the stopwatch's present reading.
    ///
    /// - Throws: `CancellationError` when the waiting task is cancelled.
    public func sleep(for duration: Duration) async throws {
        try await sleep(until: elapsed + duration)
    }
}
