import Foundation
import NamusKitIdentity
import NamusKitTesting
import Synchronization

/// An App Attest service that holds each call of the kinds a test names until the test lets it go, and counts the
/// checks of whether the device can attest, over a scripted service that records the calls. A held call reaches the
/// scripted service only once it's let go, so the scripted values are given in the order calls are let go.
final class HeldAppAttest: AppAttestService {
    private struct HeldCall {
        let operation: FakeAppAttest.Operation
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var supportChecks = 0
        var held: [HeldCall] = []
    }

    private let service: FakeAppAttest
    private let holding: Set<FakeAppAttest.Operation>
    private let state = Mutex(State())

    /// Creates a service that holds the calls of the kinds in `holding`, making keys by default, and answers the
    /// others at once.
    init(_ service: FakeAppAttest, holding: Set<FakeAppAttest.Operation> = [.generateKey]) {
        self.service = service
        self.holding = holding
    }

    var isSupported: Bool {
        state.withLock { $0.supportChecks += 1 }
        return service.isSupported
    }

    /// How many times the device was asked whether it can attest.
    var supportChecks: Int {
        state.withLock { $0.supportChecks }
    }

    /// How many calls of `operation` are being held.
    func callsHeld(_ operation: FakeAppAttest.Operation) -> Int {
        state.withLock { $0.held.count { $0.operation == operation } }
    }

    /// Lets the held calls of `operation` go on: the first `count` of them in the order they came, or all of them.
    func release(_ operation: FakeAppAttest.Operation, first count: Int = .max) {
        let released = state.withLock { state in
            var released: [HeldCall] = []
            var kept: [HeldCall] = []
            for call in state.held {
                if call.operation == operation, released.count < count {
                    released.append(call)
                } else {
                    kept.append(call)
                }
            }
            state.held = kept
            return released
        }
        for call in released {
            call.continuation.resume()
        }
    }

    func generateKey() async throws(AppAttestError) -> String {
        await hold(.generateKey)
        return try service.generateKey()
    }

    func attestKey(_ keyID: String, clientDataHash: Data) async throws(AppAttestError) -> Data {
        await hold(.attestKey)
        return try service.attestKey(keyID, clientDataHash: clientDataHash)
    }

    func generateAssertion(_ keyID: String, clientDataHash: Data) async throws(AppAttestError) -> Data {
        await hold(.generateAssertion)
        return try service.generateAssertion(keyID, clientDataHash: clientDataHash)
    }

    /// Waits until the test lets the call go, if calls of its kind are held.
    private func hold(_ operation: FakeAppAttest.Operation) async {
        guard holding.contains(operation) else { return }
        await withCheckedContinuation { continuation in
            state.withLock { $0.held.append(HeldCall(operation: operation, continuation: continuation)) }
        }
    }
}
