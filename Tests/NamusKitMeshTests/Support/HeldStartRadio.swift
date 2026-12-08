import Foundation
@testable import NamusKitMesh
import Synchronization

/// A radio that starts the radio it wraps at once but holds back the events until the test lets each start return,
/// as a real radio does while the system asks the person for permission.
final class HeldStartRadio: Mesh.Radio {
    private struct State {
        var waiting: [CheckedContinuation<Void, Never>] = []
        var startCount = 0
        /// Tests waiting for this many starts to be held back.
        var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

        /// Takes the watchers whose count the held starts have reached.
        mutating func takeReadyWatchers() -> [CheckedContinuation<Void, Never>] {
            let ready = watchers.filter { $0.count <= waiting.count }
            watchers.removeAll { $0.count <= waiting.count }
            return ready.map(\.continuation)
        }
    }

    private let radio: InMemoryRadio
    private let state = Mutex(State())

    init(wrapping radio: InMemoryRadio) {
        self.radio = radio
    }

    /// How many starts are waiting to return.
    var waitingStartCount: Int {
        state.withLock { $0.waiting.count }
    }

    /// How many times the radio has been started.
    var startCount: Int {
        state.withLock { $0.startCount }
    }

    func start() async -> AsyncStream<Mesh.RadioEvent> {
        state.withLock { $0.startCount += 1 }
        let events = await radio.start()
        await withCheckedContinuation { continuation in
            let ready = state.withLock { state in
                state.waiting.append(continuation)
                return state.takeReadyWatchers()
            }
            ready.forEach { $0.resume() }
        }
        return events
    }

    /// Lets the latest start held back return.
    func releaseLatestStart() {
        let continuation = state.withLock { state in
            state.waiting.popLast()
        }
        continuation?.resume()
    }

    /// Waits until `count` starts are held back.
    func waitForStarts(count: Int) async {
        await withCheckedContinuation { continuation in
            let isReached = state.withLock { state in
                guard state.waiting.count < count else { return true }
                state.watchers.append((count, continuation))
                return false
            }
            if isReached {
                continuation.resume()
            }
        }
    }

    func stop() async {
        await radio.stop()
    }

    func send(_ datagram: Data, over link: Mesh.LinkID) async throws(MeshError) {
        try await radio.send(datagram, over: link)
    }

    func disconnect(_ link: Mesh.LinkID) async {
        await radio.disconnect(link)
    }
}
