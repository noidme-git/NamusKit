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

/// A clock that moves only when a test moves it.
///
/// Sleepers wait until ``advance(by:)`` takes the clock past their deadline, ``waitForSleepers(_:)`` tells a test
/// when the code under test has started waiting, ``pendingWaits`` how long each wait has left, and
/// ``startedSleepCount`` when the code has started a new wait.
final class ManualClock: Clock {
    private struct Sleeper {
        let id: UInt64
        let deadline: TestInstant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct Watcher {
        let id: UInt64
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var now = TestInstant(offset: .zero)
        var lastID: UInt64 = 0
        var sleepers: [Sleeper] = []
        var startedSleeps = 0
        var watchers: [Watcher] = []
    }

    private typealias Resumption = CheckedContinuation<Void, Never>

    private let state = Mutex(State())

    var now: TestInstant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    /// How many sleeps are waiting for the clock to move.
    var sleeperCount: Int {
        state.withLock { $0.sleepers.count }
    }

    /// How many sleeps have started waiting for the clock to move, those that have ended since included.
    ///
    /// Read before an event that the code under test answers by starting a new wait, it tells when the answer has
    /// come, however late the code's task runs: even when the new wait looks the same as one that ended meanwhile.
    var startedSleepCount: Int {
        state.withLock { $0.startedSleeps }
    }

    /// How long each waiting sleep has left, shortest first.
    var pendingWaits: [Duration] {
        state.withLock { state in
            state.sleepers.map { state.now.duration(to: $0.deadline) }.sorted()
        }
    }

    func sleep(until deadline: TestInstant, tolerance: Duration?) async throws {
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
                    state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    state.startedSleeps += 1
                    let waiting = state.sleepers.count
                    let ready = state.watchers.filter { $0.count <= waiting }.map(\.continuation)
                    state.watchers.removeAll { $0.count <= waiting }
                    return (nil, ready)
                }
                ready.forEach { $0.resume() }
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

    /// Moves the clock by `duration`, and ends every sleep whose deadline it passes, the earliest first.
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

    /// Returns once at least `count` sleeps are waiting for the clock to move, or when the test is cancelled first, as
    /// at its time limit.
    func waitForSleepers(_ count: Int) async {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                let isReady = state.withLock { state in
                    guard state.sleepers.count < count, !Task.isCancelled else { return true }
                    state.watchers.append(Watcher(id: id, count: count, continuation: continuation))
                    return false
                }
                if isReady {
                    continuation.resume()
                }
            }
        } onCancel: {
            let watcher = state.withLock { state in
                state.watchers.firstIndex { $0.id == id }.map { state.watchers.remove(at: $0) }
            }
            watcher?.continuation.resume()
        }
    }
}
