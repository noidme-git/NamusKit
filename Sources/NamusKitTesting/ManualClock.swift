import Foundation
import Synchronization

/// A clock that moves only when a test moves it.
///
/// Pass it wherever the kits take a `some Clock<Duration>`, and its ``date`` wherever they take a `now` closure, so
/// timers, retries, timeouts and the dates written beside them all follow the same hand-moved time:
///
/// ```swift
/// let clock = ManualClock()
/// let client = APIClient(baseURL: server.baseURL, route: server.makeRoute(), timeout: .seconds(10), clock: clock)
/// let log = Log(category: "test", sink: sink, now: { clock.date })
///
/// let response = Task { try await client.send(.profile) }
/// await server.waitForRequests(count: 1)  // the request is under way
/// await clock.waitForSleepers(count: 1)   // and its timeout is running
/// clock.advance(by: .seconds(10))         // the timeout ends it; nothing really slept
/// ```
///
/// It behaves like the system's clocks where code depends on it: a sleep whose deadline has passed ends at once, a
/// sleep in a cancelled task throws `CancellationError`, and cancelling a sleeping task ends its sleep with
/// `CancellationError`.
///
/// Sleeps that one move ends are resumed in deadline order, but the woken tasks may run in any order; when order
/// matters, advance to one deadline at a time and wait in between.
///
/// ``advance(by:)`` moves the time in one step, so a sleep that starts after the move is measured from the new time. To
/// step a repeating timer through several firings, advance one interval at a time and wait for the next sleep in
/// between.
public final class ManualClock: Clock, Sendable {
    /// A moment on this clock.
    public typealias Instant = TestInstant

    private struct Sleeper {
        let deadline: TestInstant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = TestInstant.start
        var dateAdjustment = Duration.zero
        var lastID: UInt64 = 0
        var sleepers: [UInt64: Sleeper] = [:]
        var sleeperWaiters = CountWaiters()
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

    /// The finest step the clock tells apart: any, since it moves only by hand.
    public var minimumResolution: Duration {
        .zero
    }

    /// The date the clock's present moment stands for: ``startDate``, moved on as the clock moves and by every
    /// ``adjustDate(by:)``.
    public var date: Date {
        state.withLock { state in
            startDate.addingTimeInterval((state.now.offset + state.dateAdjustment).timeInterval)
        }
    }

    /// How many sleeps are waiting for the clock to move.
    public var sleeperCount: Int {
        state.withLock { $0.sleepers.count }
    }

    /// The deadline of the earliest sleep still waiting, or nil when none is.
    public var nextDeadline: TestInstant? {
        state.withLock { $0.sleepers.values.map(\.deadline).min() }
    }

    /// Waits until the clock reaches `deadline`.
    ///
    /// - Parameters:
    ///   - deadline: When the sleep ends. A deadline already reached ends it at once.
    ///   - tolerance: Ignored: the sleep ends exactly when the clock reaches the deadline.
    /// - Throws: `CancellationError` when the sleeping task is cancelled, before or during the sleep.
    public func sleep(until deadline: TestInstant, tolerance: Duration? = nil) async throws {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let (outcome, ready) = state.withLock { state -> (Result<Void, any Error>?, [Resumption]) in
                    if Task.isCancelled {
                        return (.failure(CancellationError()), [])
                    }
                    if deadline <= state.now {
                        return (.success(()), [])
                    }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return (nil, state.sleeperWaiters.takeReady(reaching: state.sleepers.count))
                }
                ready.forEach { $0.resume() }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            let sleeper = state.withLock { $0.sleepers.removeValue(forKey: id) }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock on by `duration`, and ends every sleep whose deadline it reaches.
    ///
    /// The sleeps are resumed in deadline order, but the woken tasks may run in any order. A negative duration moves
    /// the clock back, which the system's clocks never do: use it only to test code that must cope with time going
    /// backwards. The ``date`` moves with the clock.
    ///
    /// - Parameter duration: How far to move the clock.
    public func advance(by duration: Duration) {
        move { $0.advanced(by: duration) }
    }

    /// Moves the clock to `instant`, and ends every sleep whose deadline it reaches.
    ///
    /// The sleeps are resumed in deadline order, but the woken tasks may run in any order.
    ///
    /// - Parameter instant: Where the clock moves to. An earlier moment moves it back, as with a negative
    ///   ``advance(by:)``.
    public func advance(to instant: TestInstant) {
        move { _ in instant }
    }

    /// Moves the ``date`` by `duration` without moving the clock, as when someone sets the device's clock: no sleep
    /// ends, and a negative duration sets the date back.
    ///
    /// - Parameter duration: How far to move the date.
    public func adjustDate(by duration: Duration) {
        state.withLock { $0.dateAdjustment += duration }
    }

    /// Returns once at least `count` sleeps are waiting for the clock to move, such as to be sure the code under test
    /// has started its timer before the test advances the clock. It returns early if the waiting task is cancelled.
    ///
    /// - Parameter count: How many sleeps to wait for.
    public func waitForSleepers(count: Int) async {
        let id = state.withLock { $0.sleeperWaiters.makeID() }
        await CountWaiters.wait { continuation in
            state.withLock { state in
                guard !Task.isCancelled, state.sleepers.count < count else { return false }
                state.sleeperWaiters.add(continuation, id: id, count: count)
                return true
            }
        } dequeue: {
            self.state.withLock { $0.sleeperWaiters.remove(id) }
        }
    }

    private typealias Resumption = CheckedContinuation<Void, Never>

    /// Moves the clock to the moment `target` gives for the present one, and ends the sleeps that are then due.
    private func move(_ target: (TestInstant) -> TestInstant) {
        let due = state.withLock { state in
            state.now = target(state.now)
            let now = state.now
            let due = state.sleepers
                .filter { $0.value.deadline <= now }
                .sorted { ($0.value.deadline, $0.key) < ($1.value.deadline, $1.key) }
            for (id, _) in due {
                state.sleepers[id] = nil
            }
            return due.map(\.value.continuation)
        }
        due.forEach { $0.resume() }
    }
}
