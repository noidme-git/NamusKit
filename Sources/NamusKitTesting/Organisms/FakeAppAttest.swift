import Foundation
import NamusKitIdentity
import Synchronization

/// An App Attest service for tests: it gives the key IDs and proofs a test scripts, says whether the device can
/// attest as the test sets it, and records every call with the key ID and client-data hash it was given.
///
/// ```swift
/// let service = FakeAppAttest(keyIDs: ["install-key"], attestations: [Data("attested".utf8)])
/// let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
/// let clientData = AttestationClientData.attestation(label: "example-v1", server: server, keyID: "install-key")
///
/// let proof = try await attestation.proof(attestationData: { _ in clientData }, assertionData: assertionData)
/// #expect(proof == .attestation(keyID: "install-key", data: Data("attested".utf8)))
/// #expect(service.calls == [.generateKey, .attestKey(keyID: "install-key", clientDataHash: clientData.hash)])
/// ```
///
/// Once the scripted values run out it numbers its own, counting the calls of each kind from 1: key IDs `key-1`,
/// `key-2` and on, attestations the UTF-8 bytes of `attestation-1` and on, and assertions those of `assertion-1` and
/// on. It never fails, and it answers every call even while ``isSupported`` is false, so a test checks from
/// ``calls`` that the code under test asked nothing of a device that can't attest.
public final class FakeAppAttest: AppAttestService {
    /// A call the service received.
    public enum Call: Sendable, Equatable {
        /// ``FakeAppAttest/generateKey()``.
        case generateKey
        /// ``FakeAppAttest/attestKey(_:clientDataHash:)``, with the key ID and client-data hash it was given.
        case attestKey(keyID: String, clientDataHash: Data)
        /// ``FakeAppAttest/generateAssertion(_:clientDataHash:)``, with the key ID and client-data hash it was given.
        case generateAssertion(keyID: String, clientDataHash: Data)
    }

    private struct State {
        var isSupported: Bool
        var keyIDs: [String]
        var attestations: [Data]
        var assertions: [Data]
        var calls: [Call] = []
        var keyCount = 0
        var attestationCount = 0
        var assertionCount = 0
    }

    private let state: Mutex<State>

    /// Creates a service that gives the scripted values first, in order, then numbered ones.
    ///
    /// - Parameters:
    ///   - isSupported: Whether the device can attest; true by default.
    ///   - keyIDs: The IDs of the first keys it makes.
    ///   - attestations: The first attestation objects it gives.
    ///   - assertions: The first assertion objects it gives.
    public init(isSupported: Bool = true, keyIDs: [String] = [], attestations: [Data] = [], assertions: [Data] = []) {
        state = Mutex(
            State(isSupported: isSupported, keyIDs: keyIDs, attestations: attestations, assertions: assertions)
        )
    }

    /// Whether the device can attest, as the test sets it.
    public var isSupported: Bool {
        get { state.withLock { $0.isSupported } }
        set { state.withLock { $0.isSupported = newValue } }
    }

    /// The calls the service has received, in the order they came.
    public var calls: [Call] {
        state.withLock { $0.calls }
    }

    /// The next scripted key ID, or `key-<n>` once they run out.
    public func generateKey() -> String {
        state.withLock { state in
            state.calls.append(.generateKey)
            state.keyCount += 1
            return state.keyIDs.isEmpty ? "key-\(state.keyCount)" : state.keyIDs.removeFirst()
        }
    }

    /// The next scripted attestation object, or the bytes of `attestation-<n>` once they run out.
    ///
    /// - Parameters:
    ///   - keyID: The key to attest, recorded.
    ///   - clientDataHash: The hash of the client data, recorded.
    public func attestKey(_ keyID: String, clientDataHash: Data) -> Data {
        state.withLock { state in
            state.calls.append(.attestKey(keyID: keyID, clientDataHash: clientDataHash))
            state.attestationCount += 1
            return state.attestations.isEmpty
                ? Data("attestation-\(state.attestationCount)".utf8)
                : state.attestations.removeFirst()
        }
    }

    /// The next scripted assertion object, or the bytes of `assertion-<n>` once they run out.
    ///
    /// - Parameters:
    ///   - keyID: The key to sign with, recorded.
    ///   - clientDataHash: The hash of the client data, recorded.
    public func generateAssertion(_ keyID: String, clientDataHash: Data) -> Data {
        state.withLock { state in
            state.calls.append(.generateAssertion(keyID: keyID, clientDataHash: clientDataHash))
            state.assertionCount += 1
            return state.assertions.isEmpty
                ? Data("assertion-\(state.assertionCount)".utf8)
                : state.assertions.removeFirst()
        }
    }
}
