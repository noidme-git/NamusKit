import Foundation
import NamusKitIdentity
import Synchronization

/// An App Attest service for tests: it gives the key IDs and proofs a test scripts, fails the calls a test scripts to
/// fail, says whether the device can attest as the test sets it, and records every call with the key ID and
/// client-data hash it was given.
///
/// ```swift
/// let service = FakeAppAttest(
///     keyIDs: ["install-key"], attestations: [Data("attested".utf8)], assertions: [Data("asserted".utf8)]
/// )
/// let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
/// let clientData = AttestationClientData.attestation(label: "example-v1", server: server, keyID: "install-key")
///
/// let proof = try await attestation.proof(attestationData: { _ in clientData }, assertionData: assertionData)
/// #expect(proof?.attestation == Data("attested".utf8))
/// #expect(service.calls == [
///     .generateKey,
///     .attestKey(keyID: "install-key", clientDataHash: clientData.hash),
///     .generateAssertion(keyID: "install-key", clientDataHash: assertionData.hash)
/// ])
/// ```
///
/// Once the scripted values run out it numbers its own, counting the values of each kind it gave from 1: key IDs
/// `key-1`, `key-2` and on, attestations the UTF-8 bytes of `attestation-1` and on, and assertions those of
/// `assertion-1` and on. A call fails only as ``fail(_:with:)`` scripts it, and a failed call gives no value, so it
/// uses up neither a scripted one nor a number. It answers every call even while ``isSupported`` is false, so a test
/// checks from ``calls`` that the code under test asked nothing of a device that can't attest.
///
/// ```swift
/// service.fail(.generateAssertion, with: .invalidKey)   // as after the app was deleted and installed again
/// ```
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

    /// A kind of call, to script failures for.
    public enum Operation: Sendable, Hashable {
        /// ``FakeAppAttest/generateKey()``.
        case generateKey
        /// ``FakeAppAttest/attestKey(_:clientDataHash:)``.
        case attestKey
        /// ``FakeAppAttest/generateAssertion(_:clientDataHash:)``.
        case generateAssertion
    }

    private struct State {
        var isSupported: Bool
        var keyIDs: [String]
        var attestations: [Data]
        var assertions: [Data]
        var failures: [Operation: [AppAttestError]] = [:]
        var calls: [Call] = []
        var keyCount = 0
        var attestationCount = 0
        var assertionCount = 0

        /// Throws the next failure scripted for `operation`, if there is one, and forgets it.
        mutating func throwScriptedFailure(of operation: Operation) throws(AppAttestError) {
            guard let failure = failures[operation]?.first else { return }
            failures[operation]?.removeFirst()
            throw failure
        }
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

    /// Makes the next calls of `operation` throw `errors`, one a call, in order, after any it was scripted to throw
    /// already; the calls after them answer as before.
    ///
    /// - Parameters:
    ///   - operation: The kind of call that fails.
    ///   - errors: What each of the next calls throws.
    public func fail(_ operation: Operation, with errors: AppAttestError...) {
        state.withLock { $0.failures[operation, default: []] += errors }
    }

    /// The next scripted key ID, or `key-<n>` once they run out.
    ///
    /// - Throws: The next failure ``fail(_:with:)`` scripted for it.
    public func generateKey() throws(AppAttestError) -> String {
        try state.withLock { state throws(AppAttestError) in
            state.calls.append(.generateKey)
            try state.throwScriptedFailure(of: .generateKey)
            state.keyCount += 1
            return state.keyIDs.isEmpty ? "key-\(state.keyCount)" : state.keyIDs.removeFirst()
        }
    }

    /// The next scripted attestation object, or the bytes of `attestation-<n>` once they run out.
    ///
    /// - Parameters:
    ///   - keyID: The key to attest, recorded.
    ///   - clientDataHash: The hash of the client data, recorded.
    /// - Throws: The next failure ``fail(_:with:)`` scripted for it.
    public func attestKey(_ keyID: String, clientDataHash: Data) throws(AppAttestError) -> Data {
        try state.withLock { state throws(AppAttestError) in
            state.calls.append(.attestKey(keyID: keyID, clientDataHash: clientDataHash))
            try state.throwScriptedFailure(of: .attestKey)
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
    /// - Throws: The next failure ``fail(_:with:)`` scripted for it.
    public func generateAssertion(_ keyID: String, clientDataHash: Data) throws(AppAttestError) -> Data {
        try state.withLock { state throws(AppAttestError) in
            state.calls.append(.generateAssertion(keyID: keyID, clientDataHash: clientDataHash))
            try state.throwScriptedFailure(of: .generateAssertion)
            state.assertionCount += 1
            return state.assertions.isEmpty
                ? Data("assertion-\(state.assertionCount)".utf8)
                : state.assertions.removeFirst()
        }
    }
}
