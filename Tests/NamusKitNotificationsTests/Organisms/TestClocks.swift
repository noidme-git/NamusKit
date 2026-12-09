import Foundation
import Synchronization

/// A moment on a ``ManualClock``: how far it is from the clock's start.
struct ManualInstant: InstantProtocol {
    var offset: Duration

    func advanced(by duration: Duration) -> ManualInstant {
        ManualInstant(offset: offset + duration)
    }

    func duration(to other: ManualInstant) -> Duration {
        other.offset - offset
    }

    static func < (lhs: ManualInstant, rhs: ManualInstant) -> Bool {
        lhs.offset < rhs.offset
    }
}

/// A clock that moves only when a test moves it, so a time limit runs out exactly when the test says.
///
/// ``waitForSleepers(_:)`` tells a test when the code under test has started waiting on the clock.
final class ManualClock: Clock {
    private struct Sleeper {
        let id: Int
        let deadline: ManualInstant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct Watcher {
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var now = ManualInstant(offset: .zero)
        var nextID = 0
        var sleepers: [Sleeper] = []
        var watchers: [Watcher] = []
    }

    private let state = Mutex(State())

    var now: ManualInstant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    /// How many sleeps are waiting for the clock to move.
    var sleeperCount: Int {
        state.withLock { $0.sleepers.count }
    }

    func sleep(until deadline: ManualInstant, tolerance: Duration?) async throws {
        let id = state.withLock { state in
            defer { state.nextID += 1 }
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let (outcome, ready) = state.withLock { state -> (Result<Void, any Error>?, [Watcher]) in
                    if Task.isCancelled {
                        return (.failure(CancellationError()), [])
                    }
                    if deadline <= state.now {
                        return (.success(()), [])
                    }
                    state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    let waiting = state.sleepers.count
                    let ready = state.watchers.filter { $0.count <= waiting }
                    state.watchers.removeAll { $0.count <= waiting }
                    return (nil, ready)
                }
                for watcher in ready {
                    watcher.continuation.resume()
                }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            let sleeper = state.withLock { state in
                state.sleepers.firstIndex { $0.id == id }.map { state.sleepers.remove(at: $0) }
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock on by `duration`, and ends every sleep whose deadline it passes.
    func advance(by duration: Duration) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let now = state.now
            let due = state.sleepers.filter { $0.deadline <= now }
            state.sleepers.removeAll { $0.deadline <= now }
            return due
        }
        for sleeper in due {
            sleeper.continuation.resume()
        }
    }

    /// Returns once at least `count` sleeps are waiting for the clock to move.
    func waitForSleepers(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isReady = state.withLock { state in
                guard state.sleepers.count < count else { return true }
                state.watchers.append(Watcher(count: count, continuation: continuation))
                return false
            }
            if isReady {
                continuation.resume()
            }
        }
    }
}

/// The time now, as a test sets it: for the parts of the kit that read the date.
final class TestDate: Sendable {
    private let date: Mutex<Date>

    init(_ date: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.date = Mutex(date)
    }

    /// The time now.
    var now: Date {
        date.withLock { $0 }
    }

    /// A clock to inject: it reads this date.
    var clock: @Sendable () -> Date {
        { self.now }
    }

    /// Moves the time on by `seconds`.
    func advance(by seconds: TimeInterval) {
        date.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}
