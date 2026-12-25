import Foundation
import NamusKitIdentity
import NamusKitTesting
import Synchronization

/// An App Attest service that holds each key it's asked for until the test lets it go, and counts the checks of
/// whether the device can attest, over a scripted service that records the calls.
final class HeldAppAttest: AppAttestService {
    private struct State {
        var supportChecks = 0
        var heldKeys: [CheckedContinuation<Void, Never>] = []
    }

    private let service: FakeAppAttest
    private let state = Mutex(State())

    init(_ service: FakeAppAttest) {
        self.service = service
    }

    var isSupported: Bool {
        state.withLock { $0.supportChecks += 1 }
        return service.isSupported
    }

    /// How many times the device was asked whether it can attest.
    var supportChecks: Int {
        state.withLock { $0.supportChecks }
    }

    /// How many keys are being held.
    var keysHeld: Int {
        state.withLock { $0.heldKeys.count }
    }

    /// Lets every held key be made.
    func releaseKeys() {
        let held = state.withLock { state in
            defer { state.heldKeys = [] }
            return state.heldKeys
        }
        for continuation in held {
            continuation.resume()
        }
    }

    func generateKey() async throws(AppAttestError) -> String {
        await withCheckedContinuation { continuation in
            state.withLock { $0.heldKeys.append(continuation) }
        }
        return try service.generateKey()
    }

    func attestKey(_ keyID: String, clientDataHash: Data) throws(AppAttestError) -> Data {
        try service.attestKey(keyID, clientDataHash: clientDataHash)
    }

    func generateAssertion(_ keyID: String, clientDataHash: Data) throws(AppAttestError) -> Data {
        try service.generateAssertion(keyID, clientDataHash: clientDataHash)
    }
}
