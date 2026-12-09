import Foundation

/// An injected clock seen as time since a start, so its moments can be kept and compared as plain durations whatever
/// the clock's own `Instant` type is.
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

/// A moment, on two clocks: the monotonic time since the mesh began, for its timers, and the date, for the timestamps
/// in packets that other devices compare with their own clocks.
struct Moment: Sendable, Hashable {
    var elapsed: Duration
    var date: Date

    /// The date in milliseconds since 1970, as packets carry it.
    var timestamp: UInt64 {
        UInt64(max(0, (date.timeIntervalSince1970 * 1000).rounded()))
    }
}
