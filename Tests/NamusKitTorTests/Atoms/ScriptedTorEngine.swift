import Foundation
@testable import NamusKitTor
import Synchronization

/// A Tor engine a test drives by hand: it records its calls, and its bootstrap, proxy and run end when the test says.
final class ScriptedTorEngine: TorEngine {
    /// A call the client made.
    enum Call: Equatable {
        case start(dataDirectory: URL, socksPort: UInt16)
        case stop
    }

    private struct State {
        var status = TorEngineStatus(isRunning: false, bootstrapPercent: 0, socksPort: nil)
        var calls: [Call] = []
        var startErrors: [TorError] = []
        var heldStarts: [CheckedContinuation<Void, Never>] = []
        var isHoldingStarts = false
        var callWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []
    }

    private let state = Mutex(State())

    // MARK: TorEngine

    func start(dataDirectory: URL, socksPort: UInt16) async throws(TorError) {
        let isHeld = record(.start(dataDirectory: dataDirectory, socksPort: socksPort))
        if isHeld {
            await withCheckedContinuation { continuation in
                state.withLock { $0.heldStarts.append(continuation) }
            }
        }
        let error = state.withLock { state -> TorError? in
            if !state.startErrors.isEmpty {
                return state.startErrors.removeFirst()
            }
            state.status = TorEngineStatus(isRunning: true, bootstrapPercent: 0, socksPort: nil)
            return nil
        }
        if let error {
            throw error
        }
    }

    func status() -> TorEngineStatus {
        state.withLock { $0.status }
    }

    func stop() async {
        record(.stop)
        state.withLock { $0.status = TorEngineStatus(isRunning: false, bootstrapPercent: 0, socksPort: nil) }
    }

    // MARK: What the test reads

    /// The calls the client made, in order.
    var calls: [Call] {
        state.withLock { $0.calls }
    }

    /// Returns once the client has made at least `count` calls.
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

    /// Finishes the bootstrap, with the proxy listening on `port`.
    func finishBootstrap(port: UInt16) {
        state.withLock { state in
            state.status.bootstrapPercent = 100
            state.status.socksPort = port
        }
    }

    /// Moves the proxy to `port`, or closes it with nil.
    func listen(on port: UInt16?) {
        state.withLock { $0.status.socksPort = port }
    }

    /// Ends the engine's run on its own, as a crash or a failed bootstrap does.
    func exit() {
        state.withLock { $0.status = TorEngineStatus(isRunning: false, bootstrapPercent: 0, socksPort: nil) }
    }

    /// Makes the next starts fail with `errors`, one each.
    func failStarts(with errors: TorError...) {
        state.withLock { $0.startErrors += errors }
    }

    /// Keeps starts from returning until ``releaseStarts()``.
    func holdStarts() {
        state.withLock { $0.isHoldingStarts = true }
    }

    /// Lets every held start return, and the next ones return at once.
    func releaseStarts() {
        let held = state.withLock { state in
            state.isHoldingStarts = false
            defer { state.heldStarts = [] }
            return state.heldStarts
        }
        held.forEach { $0.resume() }
    }

    /// Records `call`, wakes the waiters it satisfies, and returns whether a start is held.
    @discardableResult
    private func record(_ call: Call) -> Bool {
        let (isHeld, ready) = state.withLock { state in
            state.calls.append(call)
            let count = state.calls.count
            let ready = state.callWaiters.filter { $0.count <= count }.map(\.continuation)
            state.callWaiters.removeAll { $0.count <= count }
            if case .start = call {
                return (state.isHoldingStarts, ready)
            }
            return (false, ready)
        }
        ready.forEach { $0.resume() }
        return isHeld
    }
}
