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

/// A clock whose sleeps end at once, moving its time on by as long as they asked for and recording it, so a test sees
/// every wait a molecule makes, such as a toast's time on screen, without waiting.
final class ImmediateClock: Clock {
    private struct State {
        var now = TestInstant(offset: .zero)
        var sleeps: [Duration] = []
    }

    private let state = Mutex(State())

    var now: TestInstant {
        state.withLock { $0.now }
    }

    var minimumResolution: Duration {
        .zero
    }

    /// Every wait asked for, in order.
    var sleeps: [Duration] {
        state.withLock { $0.sleeps }
    }

    func sleep(until deadline: TestInstant, tolerance: Duration?) async throws {
        try Task.checkCancellation()
        state.withLock { state in
            state.sleeps.append(max(.zero, state.now.duration(to: deadline)))
            state.now = max(state.now, deadline)
        }
        await Task.yield()
    }
}

/// A clock whose sleeps never end until their task is cancelled, as a toast's wait is when it goes first.
struct NeverClock: Clock {
    var now: TestInstant {
        TestInstant(offset: .zero)
    }

    var minimumResolution: Duration {
        .zero
    }

    func sleep(until deadline: TestInstant, tolerance: Duration?) async throws {
        // A stream that never yields ends its loop only when the waiting task is cancelled.
        for await _ in AsyncStream<Never> { _ in } {}
        try Task.checkCancellation()
    }
}
