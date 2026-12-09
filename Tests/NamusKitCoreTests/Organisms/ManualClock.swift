import Synchronization

/// A clock that moves only when a test advances it, so time limits are tested without waiting.
///
/// Every sleep that has to wait is announced on ``sleeps`` with its deadline, so a test can wait for a timer to be
/// set before moving the clock past it. A cancelled sleep throws `CancellationError`, as the system clocks' do.
final class ManualClock: Clock {
    /// A moment on the clock: how long after the clock's start it is.
    struct Instant: InstantProtocol {
        var offset: Swift.Duration

        func advanced(by duration: Swift.Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Swift.Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        var deadline: Instant
        var continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var lastSleepID = 0
        var sleepers: [Int: Sleeper] = [:]
        /// Sleeps cancelled before they started waiting.
        var cancelledSleepIDs: Set<Int> = []
    }

    private let state = Mutex(State())

    /// The deadline of every sleep that has to wait, in the order they start.
    let sleeps: AsyncStream<Instant>
    private let sleepStarted: AsyncStream<Instant>.Continuation

    init() {
        (sleeps, sleepStarted) = AsyncStream.makeStream(of: Instant.self)
    }

    var now: Instant {
        state.withLock { $0.now }
    }

    var minimumResolution: Swift.Duration {
        .zero
    }

    /// How many sleeps are waiting for the clock to reach their deadline.
    var waitingSleepCount: Int {
        state.withLock { $0.sleepers.count }
    }

    func sleep(until deadline: Instant, tolerance: Swift.Duration? = nil) async throws {
        let id = state.withLock { state in
            state.lastSleepID += 1
            return state.lastSleepID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let answer: Result<Void, any Error>? = state.withLock { state in
                    if state.cancelledSleepIDs.remove(id) != nil {
                        return .failure(CancellationError())
                    }
                    if deadline <= state.now {
                        return .success(())
                    }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return nil
                }
                if let answer {
                    continuation.resume(with: answer)
                } else {
                    sleepStarted.yield(deadline)
                }
            }
        } onCancel: {
            let sleeper: Sleeper? = state.withLock { state in
                if let sleeper = state.sleepers.removeValue(forKey: id) {
                    return sleeper
                }
                // Not waiting: it either woke already, or hasn't started and throws as soon as it does.
                state.cancelledSleepIDs.insert(id)
                return nil
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock forward by `duration`, waking every sleep whose deadline it reaches.
    func advance(by duration: Swift.Duration) {
        let due: [Sleeper] = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            let dueIDs = state.sleepers.filter { $0.value.deadline <= now }.map(\.key)
            return dueIDs.compactMap { state.sleepers.removeValue(forKey: $0) }
        }
        for sleeper in due {
            sleeper.continuation.resume()
        }
    }
}
