import Foundation
import Synchronization

/// A moment on a test clock: how far it is from the clock's start.
struct TestInstant: InstantProtocol {
    var offset: Duration

    func advanced(by duration: Duration) -> TestInstant {
        TestInstant(offset: offset + duration)
    }

    func duration(to other: TestInstant) -> Duration {
        other.offset - offset
    }

    static func < (lhs: TestInstant, rhs: TestInstant) -> Bool {
        lhs.offset < rhs.offset
    }
}

/// A clock that moves only when a test moves it, with the date it stands for, so an outbox's `now` can follow it.
///
/// Sleepers wait until ``advance(by:)`` takes the clock past their deadline.
final class TestClock: Clock {
    private struct Sleeper {
        let id: UInt64
        let deadline: TestInstant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = TestInstant(offset: .zero)
        var lastID: UInt64 = 0
        var sleepers: [Sleeper] = []
    }

    /// The date the clock's start stands for.
    let startDate: Date

    private let state = Mutex(State())

    /// A clock at `startDate`: a whole number of seconds, so dates the outbox works out from it are exact.
    init(startDate: Date = testStartDate) {
        self.startDate = startDate
    }

    var now: TestInstant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    /// The date the clock's present moment stands for.
    var date: Date {
        let offset = now.offset.components
        return startDate.addingTimeInterval(Double(offset.seconds) + Double(offset.attoseconds) / 1e18)
    }

    func sleep(until deadline: TestInstant, tolerance: Duration?) async throws {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome = state.withLock { state -> Result<Void, any Error>? in
                    if Task.isCancelled {
                        return .failure(CancellationError())
                    }
                    if deadline <= state.now {
                        return .success(())
                    }
                    state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    return nil
                }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            let sleeper = self.state.withLock { state in
                state.sleepers.firstIndex { $0.id == id }.map { state.sleepers.remove(at: $0) }
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// How long each sleep under way still waits, shortest first: what a test checks to know a deadline, rather than
    /// guess from what has or hasn't happened yet.
    var pendingWaits: [Duration] {
        state.withLock { state in
            state.sleepers.map { state.now.duration(to: $0.deadline) }.sorted()
        }
    }

    /// Moves the clock by `duration`, and ends every sleep whose deadline it passes.
    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            let due = state.sleepers.filter { $0.deadline <= now }.sorted { $0.deadline < $1.deadline }
            state.sleepers.removeAll { $0.deadline <= now }
            return due
        }
        due.forEach { $0.continuation.resume() }
    }
}
