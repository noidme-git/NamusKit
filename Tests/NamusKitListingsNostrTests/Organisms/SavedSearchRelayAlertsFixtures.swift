import Foundation
import NamusKitTesting
import Synchronization

/// A stub matcher: it answers each request 204 while it's up and 503 while it's down, unless a test queues another
/// answer, which may come late.
final class StubMatcher: Sendable {
    let server: StubServer
    private let state: State

    /// A matcher whose late answers wait on `clock`.
    init(answeringOn clock: some Clock<Duration> = ImmediateClock()) {
        let state = State()
        self.state = state
        server = StubServer(clock: clock) { _ in state.isDown.withLock { $0 } ? .status(503) : .status(204) }
    }

    /// Takes the matcher down, so it answers 503, or brings it back up.
    func setDown(_ down: Bool) {
        state.isDown.withLock { $0 = down }
    }

    /// Whether the matcher is down, which its answers read.
    private final class State: Sendable {
        let isDown = Mutex(false)
    }
}

/// The app's pass book before the device has a push token: it can't give a pass the first `refusals` times it's asked.
final class RefusingPasses: Sendable {
    private let refusalsLeft: Mutex<Int>

    init(refusals: Int) {
        refusalsLeft = Mutex(refusals)
    }

    /// The pass, or the error the app's book throws before it can make one.
    func pass() throws -> Data {
        let refuses = refusalsLeft.withLock { left in
            defer { left = max(0, left - 1) }
            return left > 0
        }
        if refuses {
            throw CancellationError()
        }
        return SavedSearchRelayAlertsTests.pass
    }
}

/// The app's pass book, holding every pass back until the test lets them go.
final class HeldPasses: Sendable {
    private struct State {
        var asks = 0
        var isOpen = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// How many times a pass has been asked for.
    var asks: Int {
        state.withLock { $0.asks }
    }

    /// The pass, once the test lets passes go.
    func pass() async -> Data {
        await withCheckedContinuation { continuation in
            let goes = state.withLock { state in
                state.asks += 1
                guard !state.isOpen else { return true }
                state.waiting.append(continuation)
                return false
            }
            if goes {
                continuation.resume()
            }
        }
        return SavedSearchRelayAlertsTests.pass
    }

    /// Lets every pass asked for go, and those asked for from now on.
    func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting {
            continuation.resume()
        }
    }
}
