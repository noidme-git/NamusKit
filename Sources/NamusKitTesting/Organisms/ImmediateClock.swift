import Foundation
import Synchronization

/// A clock whose sleeps end at once: each one moves the clock on by as long as it asked for, and is recorded.
///
/// Use it where a test cares how long the code under test waits, not when, such as the delays between retries:
///
/// ```swift
/// let clock = ImmediateClock()
/// let client = APIClient(baseURL: server.baseURL, route: server.makeRoute(), timeout: nil, clock: clock)
/// _ = try await client.send(.profile)
/// #expect(clock.sleeps == [.seconds(1), .seconds(2)])
/// ```
///
/// Don't use it to time a timeout: the timeout's own sleep would end at once too. Use a ``ManualClock`` for that.
///
/// Like the system's clocks, a sleep in a cancelled task throws `CancellationError`, and a sleep whose deadline has
/// passed records a wait of zero and leaves the clock where it is.
public final class ImmediateClock: Clock, Sendable {
    /// A moment on this clock.
    public typealias Instant = TestInstant

    private struct State {
        var now = TestInstant.start
        var sleeps: [Duration] = []
    }

    /// The date the clock's start stands for.
    public let startDate: Date

    private let state = Mutex(State())

    /// Creates a clock at its start.
    ///
    /// - Parameter startDate: The date the clock's start stands for. By default 1 January 2026, 00:00 UTC: a whole
    ///   second, so dates worked out from it are exact.
    public init(startDate: Date = Date(timeIntervalSince1970: 1_767_225_600)) {
        self.startDate = startDate
    }

    /// The clock's present moment.
    public var now: TestInstant {
        state.withLock { $0.now }
    }

    /// The finest step the clock tells apart: any, since its sleeps take no time.
    public var minimumResolution: Duration {
        .zero
    }

    /// The date the clock's present moment stands for: ``startDate``, moved on by every sleep and every
    /// ``advance(by:)``.
    public var date: Date {
        startDate.addingTimeInterval(now.offset.timeInterval)
    }

    /// How long each sleep waited, in the order they started.
    public var sleeps: [Duration] {
        state.withLock { $0.sleeps }
    }

    /// Ends at once, moving the clock on to `deadline` if it hasn't reached it, and records the wait.
    ///
    /// - Parameters:
    ///   - deadline: When the sleep would end on a real clock.
    ///   - tolerance: Ignored.
    /// - Throws: `CancellationError` when the sleeping task is cancelled.
    public func sleep(until deadline: TestInstant, tolerance: Duration? = nil) async throws {
        try Task.checkCancellation()
        state.withLock { state in
            state.sleeps.append(max(.zero, state.now.duration(to: deadline)))
            state.now = max(state.now, deadline)
        }
        await Task.yield()
    }

    /// Moves the clock on by `duration`, as time passing between the events of a test, without recording a sleep.
    ///
    /// - Parameter duration: How far to move the clock.
    public func advance(by duration: Duration) {
        state.withLock { $0.now = $0.now.advanced(by: duration) }
    }
}
