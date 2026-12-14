import Foundation
@testable import NamusKitTor
import Synchronization

/// A Tor engine a test drives by hand: it records its calls, and its bootstrap, proxy and run end when the test says.
///
/// A call has its effect in the same step that records it, and a held start has its effect as it's released, so a
/// test that waits for a call, then changes the engine, is never undone by the call it waited for.
final class ScriptedTorEngine: TorEngine {
    /// A call the client made.
    enum Call: Equatable {
        case start(dataDirectory: URL, socksPort: UInt16)
        case stop
    }

    private typealias Waiter = CheckedContinuation<Void, Never>
    /// A held start, resumed with the error it throws, if any.
    private typealias HeldStart = CheckedContinuation<TorError?, Never>

    private struct State {
        var status = TorEngineStatus(isRunning: false, bootstrapPercent: 0, proxy: nil)
        var calls: [Call] = []
        var startErrors: [TorError] = []
        var heldStarts: [HeldStart] = []
        var isHoldingStarts = false
        var callWaiters: [(count: Int, continuation: Waiter)] = []

        /// Records `call`, and takes the waiters it satisfies.
        mutating func record(_ call: Call) -> [Waiter] {
            calls.append(call)
            let count = calls.count
            let ready = callWaiters.filter { $0.count <= count }.map(\.continuation)
            callWaiters.removeAll { $0.count <= count }
            return ready
        }

        /// A start's effect: the next start error, or else the engine running at 0%. Returns the error.
        mutating func applyStart() -> TorError? {
            guard startErrors.isEmpty else { return startErrors.removeFirst() }
            status = TorEngineStatus(isRunning: true, bootstrapPercent: 0, proxy: nil)
            return nil
        }
    }

    private let state = Mutex(State())

    // MARK: TorEngine

    func start(dataDirectory: URL, socksPort: UInt16) async throws(TorError) {
        let call = Call.start(dataDirectory: dataDirectory, socksPort: socksPort)
        let error = await withCheckedContinuation { (start: HeldStart) in
            let (ready, isHeld, error) = state.withLock { state in
                let ready = state.record(call)
                guard !state.isHoldingStarts else {
                    state.heldStarts.append(start)
                    return (ready, true, nil as TorError?)
                }
                return (ready, false, state.applyStart())
            }
            ready.forEach { $0.resume() }
            if !isHeld { start.resume(returning: error) }
        }
        if let error {
            throw error
        }
    }

    func status() -> TorEngineStatus {
        state.withLock { $0.status }
    }

    func stop() async {
        let ready = state.withLock { state in
            state.status = TorEngineStatus(isRunning: false, bootstrapPercent: 0, proxy: nil)
            return state.record(.stop)
        }
        ready.forEach { $0.resume() }
    }

    // MARK: What the test reads

    /// The calls the client made, in order.
    var calls: [Call] {
        state.withLock { $0.calls }
    }

    /// Returns once the client has made at least `count` calls. Each has had its effect on the engine by then, unless
    /// it's a start still held.
    func waitForCalls(count: Int) async {
        await withCheckedContinuation { continuation in
            let isDone = state.withLock { state in
                guard state.calls.count < count else { return true }
                state.callWaiters.append((count, continuation))
                return false
            }
            if isDone {
                continuation.resume()
            }
        }
    }

    // MARK: What the test does

    /// Moves the bootstrap to `percent`.
    func progress(to percent: Int) {
        state.withLock { $0.status.bootstrapPercent = percent }
    }

    /// Finishes the bootstrap, with the proxy listening at `proxy`.
    func finishBootstrap(on proxy: SOCKSProxy) {
        state.withLock { state in
            state.status.bootstrapPercent = 100
            state.status.proxy = proxy
        }
    }

    /// Moves the proxy to `proxy`, or closes it with nil.
    func listen(on proxy: SOCKSProxy?) {
        state.withLock { $0.status.proxy = proxy }
    }

    /// Ends the engine's run on its own, as a crash or a failed bootstrap does.
    func exit() {
        state.withLock { $0.status = TorEngineStatus(isRunning: false, bootstrapPercent: 0, proxy: nil) }
    }

    /// Makes the next starts fail with `errors`, one each.
    func failStarts(with errors: TorError...) {
        state.withLock { $0.startErrors += errors }
    }

    /// Keeps starts from returning until ``releaseStarts()``.
    func holdStarts() {
        state.withLock { $0.isHoldingStarts = true }
    }

    /// Lets every held start return, each having its effect on the engine as it's released, in the order they came,
    /// and the next ones return at once.
    func releaseStarts() {
        let released = state.withLock { state in
            state.isHoldingStarts = false
            let held = state.heldStarts
            state.heldStarts = []
            var released: [(start: HeldStart, error: TorError?)] = []
            for start in held {
                released.append((start, state.applyStart()))
            }
            return released
        }
        released.forEach { $0.start.resume(returning: $0.error) }
    }
}
