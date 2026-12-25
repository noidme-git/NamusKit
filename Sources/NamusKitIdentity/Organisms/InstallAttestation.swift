import Foundation
import NamusKitCore

/// Proves to a server, with App Attest, that requests come from a real install of the app on a real device.
///
/// ```swift
/// let attestation = InstallAttestation(secrets: keychain)
/// let proof = try await attestation.proof(
///     attestationData: { keyID in .attestation(label: "example-attest-v1", server: server, keyID: keyID) },
///     assertionData: .assertion(label: "example-attest-v1", server: server, challenge: challenge, loginKey: key)
/// )
/// // Send the proof, if there is one, with the login. Once the server says it accepted the proof's attestation:
/// if let proof, proof.attestation != nil { try await attestation.serverKnowsKey(proof.keyID) }
/// ```
///
/// Each proof holds the install key's ``Proof/assertion``, its signature over the client data of the request the proof
/// goes with, so the proof holds for that request alone. Until the server knows the key, the proof carries Apple's
/// ``Proof/attestation`` of the key beside it: Apple's statement that the key belongs to this app on a real device,
/// which the server keeps the key from before it checks the assertion with it. An attestation names no request, so on
/// its own it would prove nothing about the one it comes with.
///
/// The first ``proof(attestationData:assertionData:)`` makes a key in the device's secure hardware, has Apple attest
/// it, and keeps the key's ID and the attestation in the secret store. Apple attests a key once, so until the app
/// calls ``serverKnowsKey(_:)``, once the server has accepted the attestation, each proof carries the kept one again,
/// with no trip to Apple. From then on each proof is the assertion alone. An assertion is made on the device, which is
/// quick. When the server answers that it doesn't know the key, call ``reset()``, and the next proof attests a new one.
/// The key, its attestation and whether the server knows it are kept in the secret store, so they last from one launch
/// to the next.
///
/// A proof follows Apple's rules for keys, so the app needs none of DeviceCheck's errors:
///
/// - When the device doesn't hold the kept key, as for an app that was deleted and installed again with its secret
///   store kept, the proof forgets the key, and makes and attests a new one in its place.
/// - When Apple can't be reached to attest a key, the proof throws ``AppAttestError/serverUnavailable`` and keeps the
///   key, so a proof asked for later attests the same key over the same client data.
/// - When the service calls a kept key invalid as the proof attests it, as for a key Apple attested just before the
///   app stopped, the proof makes and attests a new key in its place. A key it made itself isn't replaced again: the
///   proof forgets it and throws ``AppAttestError/invalidKey``.
/// - When attesting fails in any other way, the proof forgets the key and throws the service's error.
/// - When signing an assertion fails in any other way, the proof throws the service's error and keeps the key, with
///   its attestation if the server doesn't know it yet.
///
/// A kept attestation is over the client data `attestationData` gave for the key then, so give the same client data
/// for one key each time, as ``AttestationClientData/attestation(label:server:keyID:)`` does. Client data that
/// changes, such as one with a new challenge in it, can't use the kept attestation: the proof attests a new key. What
/// ties a proof to its request is the assertion, over `assertionData`.
///
/// Attesting goes to Apple's servers and takes a while, so ask for the first proof early, ahead of the login that
/// needs it: the login's proof then carries the kept attestation. A device that can't attest, such as a simulator or a
/// Mac, gives no proof: the proof is nil, never an error, and the app goes on without one. When the secret store
/// can't be read, as a keychain before the device's first unlock, a proof throws the secret store's error and never
/// makes a new key over the one it couldn't read. Proofs asked for at once, while there's no attestation, share one
/// new key and one attestation.
///
/// The record under `key` is a format byte, 1; a state byte, 0 for a key made but not attested yet, 2 for a key
/// attested but not yet known to the server, and 1 once the server knows it; then the key ID in UTF-8 after its
/// length in two bytes, big-endian. An attested key's record goes on with the client data's hash after its length in
/// one byte, and the attestation after its length in four. A record that doesn't parse throws
/// ``IdentityError/malformedStoredData``, or ``IdentityError/unsupportedVersion`` if its first byte isn't 1, and stays
/// until ``reset()``.
///
/// A server keeps track of the keys it knows, and Apple asks for a key for each account on a device, so that a server
/// can't tie one person's accounts together by their key. So use one attestation for each server and each account on
/// it, each under its own `key`, such as one that names the server and the login.
public actor InstallAttestation {
    /// A proof of this install for one request, for a server to check against the client data it builds itself: the
    /// install key's assertion over the request's, and Apple's attestation of the key while the server doesn't know it.
    public struct Proof: Sendable, Equatable {
        /// The ID of the install's key, as the device's service gave it: for
        /// ``InstallAttestation/serverKnowsKey(_:)`` once the server accepts the attestation.
        public let keyID: String

        /// The key's assertion: its signature over the client data of the request this proof goes with, which the
        /// server checks with the key it keeps.
        public let assertion: Data

        /// Apple's attestation object for the key, over the attestation's client data, while the server doesn't know
        /// the key; nil once it does. The server checks it with Apple's root certificate, keeps the key from it, and
        /// then checks the ``assertion`` beside it.
        public let attestation: Data?

        /// Creates a proof, such as to test code that sends one.
        ///
        /// - Parameters:
        ///   - keyID: The ID of the key, as the device's service gave it.
        ///   - assertion: The key's assertion over the request's client data.
        ///   - attestation: Apple's attestation object for the key, while the server doesn't know it; nil by default.
        public init(keyID: String, assertion: Data, attestation: Data? = nil) {
            self.keyID = keyID
            self.assertion = assertion
            self.attestation = attestation
        }
    }

    /// A key Apple attested, and its attestation object.
    private struct AttestedKey: Sendable {
        let keyID: String
        let attestation: Data
    }

    private let service: any AppAttestService
    private let secrets: any SecretStore
    private let key: String
    private let log: Log
    /// The key being made, attested and kept, which every proof meanwhile waits for, until a reset cancels it.
    private var attesting: Task<AttestedKey, any Error>?
    /// How many attestations have started, so the one that ends knows whether it's still ``attesting``.
    private var attestingCount = 0

    /// Creates an attestation that keeps its key and the key's attestation in `secrets`.
    ///
    /// - Parameters:
    ///   - service: The device's App Attest service; the system's by default.
    ///   - secrets: Where the key's ID and attestation are kept, such as the keychain.
    ///   - key: The secret key the record is kept under, one for each server that checks proofs and each account on
    ///     it.
    ///   - log: Where it writes what it makes, attests, asserts and forgets, and what fails, under
    ///     "identity.install-attestation". Key IDs and proofs are never written.
    public init(
        service: any AppAttestService = SystemAppAttest(),
        secrets: any SecretStore,
        key: String = "install-attestation.key-id",
        log: Log = .disabled
    ) {
        self.service = service
        self.secrets = secrets
        self.key = key
        var log = log
        log.category = "identity.install-attestation"
        self.log = log
    }

    /// A proof of this install for one request to a server: the key's assertion over the request's client data, with
    /// the key's attestation beside it while the server doesn't know the key; or nil on a device that can't attest.
    ///
    /// - Parameters:
    ///   - attestationData: The client data of an attestation of the key with the given ID, for the server: the same
    ///     each time for one key.
    ///   - assertionData: The client data of this request, such as a login, which the assertion is over.
    /// - Returns: The proof, or nil if the device can't attest.
    /// - Throws: The secret store's error, ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if the stored record can't be read, an ``AppAttestError`` as Apple's
    ///   rules for keys leave it, such as ``AppAttestError/serverUnavailable`` when Apple can't be reached, or
    ///   `CancellationError` if ``reset()`` forgot the key while it was being attested.
    public func proof(
        attestationData: @escaping @Sendable (_ keyID: String) -> AttestationClientData,
        assertionData: AttestationClientData
    ) async throws -> Proof? {
        guard service.isSupported else {
            log.notice("This device can't attest: going on without a proof")
            return nil
        }
        do {
            return try await proofOfThisInstall(attestationData: attestationData, assertionData: assertionData)
        } catch {
            log.error("Couldn't make a proof: \(error)")
            throw error
        }
    }

    /// Records that the server accepted the attestation of the key named `keyID`, so each proof from now on is the
    /// key's assertion alone.
    ///
    /// Take the ID from the proof the server accepted. A key that has given way to another since, as after a reset
    /// while the login was out, changes nothing, so the next proof is still the new key's attestation.
    ///
    /// - Parameter keyID: The ID of the key whose attestation the server accepted.
    /// - Throws: The secret store's error, or ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if the stored record can't be read.
    public func serverKnowsKey(_ keyID: String) throws {
        do {
            switch try storedRecord() {
            case .attested(keyID, _, _)?:
                try save(.known(keyID: keyID))
                log.info("The server knows the key: proofs are assertions from now on")
            case .known(keyID)?:
                log.debug("The server already knew the key")
            default:
                log.debug("The server knows a key this attestation no longer keeps: nothing changes")
            }
        } catch {
            log.error("Couldn't record that the server knows the key: \(error)")
            throw error
        }
    }

    /// Forgets the key, so the next proof attests a new one. Call it when the server doesn't know the key, or refused
    /// its attestation.
    ///
    /// A key being made or attested meanwhile is forgotten too, never kept: the proofs waiting for it throw
    /// `CancellationError`, and a proof asked for after the reset makes a key of its own.
    ///
    /// - Throws: The secret store's error.
    public func reset() throws {
        attesting?.cancel()
        attesting = nil
        do {
            try secrets.remove(key)
        } catch {
            log.error("Couldn't forget the key: \(error)")
            throw error
        }
        log.info("Forgot the key: the next proof attests a new one")
    }

    /// The data wipe's step that runs ``reset()``, for an app to add to its registry: once the app's data is erased,
    /// the next proof attests a new key, not the one a server knew.
    ///
    /// ```swift
    /// registry.add(attestation.wipeStep())
    /// ```
    ///
    /// The step's ID is `install-attestation:` followed by the secret key the key ID is kept under, so two
    /// attestations make two steps. It runs in the wipe's `finish` phase, after the steps that may still need a proof,
    /// such as one that logs in to ask a server to delete its copies. Work the wipe leaves running, such as code that
    /// keeps retrying that deletion, mustn't ask for a proof once this step has run: the proof would attest the new key
    /// for the old login, and so tie the two together.
    public nonisolated func wipeStep() -> DataWipe.Step {
        DataWipe.Step("install-attestation:\(key)", phase: .finish) { try await self.reset() }
    }

    // MARK: - Proofs

    /// The proof the stored record calls for, once the attestation being made, if any, is kept.
    private func proofOfThisInstall(
        attestationData: @escaping @Sendable (String) -> AttestationClientData,
        assertionData: AttestationClientData
    ) async throws -> Proof {
        while let attesting {
            log.debug("Waiting for the key being attested")
            _ = try await attesting.value
        }
        // Nothing awaits from here until an assertion or an attestation starts, so the record can't change under the
        // decision.
        let keyID: String
        let attestation: Data?
        switch try storedRecord() {
        case .known(let knownKeyID)?:
            (keyID, attestation) = (knownKeyID, nil)
        case .attested(let attestedKeyID, let keptAttestation, let clientDataHash)?
            where attestationData(attestedKeyID).hash == clientDataHash:
            (keyID, attestation) = (attestedKeyID, keptAttestation)
        case .attested?:
            log.warning("The kept attestation is over other client data: attesting a new key")
            return try await attestedProof(of: .new, over: attestationData, asserting: assertionData)
        case .made(let madeKeyID)?:
            return try await attestedProof(of: .kept(madeKeyID), over: attestationData, asserting: assertionData)
        case nil:
            return try await attestedProof(of: .new, over: attestationData, asserting: assertionData)
        }
        do throws(AppAttestError) {
            let assertion = try await service.generateAssertion(keyID, clientDataHash: assertionData.hash)
            if attestation == nil {
                log.info("Signed an assertion with the key the server knows")
            } else {
                log.info("Gave the kept attestation again: the server doesn't know the key yet")
            }
            return Proof(keyID: keyID, assertion: assertion, attestation: attestation)
        } catch .invalidKey {
            log.warning("The service doesn't hold the kept key: attesting a new one")
            // Another proof may have found it invalid too, and attested a new key meanwhile.
            guard attesting == nil, try storedRecord()?.keyID == keyID else {
                return try await proofOfThisInstall(attestationData: attestationData, assertionData: assertionData)
            }
            return try await attestedProof(of: .new, over: attestationData, asserting: assertionData)
        }
    }

    /// Attests the key `start` names and keeps it, then signs `assertionData` with it: the proof of a key the server
    /// doesn't know yet. An assertion that fails throws, and keeps the key and its attestation for the next proof.
    private func attestedProof(
        of start: KeyToAttest,
        over attestationData: @escaping @Sendable (String) -> AttestationClientData,
        asserting assertionData: AttestationClientData
    ) async throws -> Proof {
        let attested = try await attest(start, over: attestationData)
        let assertion = try await service.generateAssertion(attested.keyID, clientDataHash: assertionData.hash)
        return Proof(keyID: attested.keyID, assertion: assertion, attestation: attested.attestation)
    }

    // MARK: - Keys

    /// The key an attestation starts from.
    private enum KeyToAttest {
        /// The kept key, made but not attested yet.
        case kept(String)
        /// A new key, in place of the kept one, if any.
        case new
    }

    /// Attests the key `start` names and keeps it with its attestation, in a task the proofs asked for meanwhile wait
    /// for, as the secret store doesn't hold the attestation yet. The task stops being the one they wait for as it
    /// ends.
    private func attest(
        _ start: KeyToAttest,
        over attestationData: @escaping @Sendable (String) -> AttestationClientData
    ) async throws -> AttestedKey {
        attestingCount += 1
        let count = attestingCount
        let task = Task {
            defer {
                if attestingCount == count { attesting = nil }
            }
            return try await attestAndKeep(start, over: attestationData)
        }
        attesting = task
        return try await task.value
    }

    /// Attests the key `start` names and keeps it with its attestation, as a key the server doesn't know yet, by
    /// Apple's rules for keys: after ``AppAttestError/serverUnavailable`` the key is kept, to attest it again with the
    /// same client data; after ``AppAttestError/invalidKey`` a kept key gives way to a new one, and a new key is
    /// forgotten; after any other failure the key is forgotten. Once a reset has cancelled it, nothing is kept or
    /// forgotten.
    private func attestAndKeep(
        _ start: KeyToAttest,
        over attestationData: @Sendable (String) -> AttestationClientData
    ) async throws -> AttestedKey {
        var keyID: String
        var isNew = false
        switch start {
        case .kept(let keptKeyID):
            keyID = keptKeyID
        case .new:
            keyID = try await newKey()
            isNew = true
        }
        while true {
            let clientDataHash = attestationData(keyID).hash
            let attestation: Data
            do throws(AppAttestError) {
                attestation = try await service.attestKey(keyID, clientDataHash: clientDataHash)
            } catch {
                try Task.checkCancellation()
                switch error {
                case .serverUnavailable:
                    log.debug("Kept the key, to attest it again once Apple can be reached")
                    throw error
                case .invalidKey where isNew == false:
                    log.warning("The service called the kept key invalid: attesting a new one")
                    keyID = try await newKey()
                    isNew = true
                    continue
                case .invalidKey, .failed:
                    try secrets.remove(key)
                    log.debug("Forgot the key that couldn't be attested")
                    throw error
                }
            }
            try Task.checkCancellation()
            try save(.attested(keyID: keyID, attestation: attestation, clientDataHash: clientDataHash))
            log.info("Attested the key")
            return AttestedKey(keyID: keyID, attestation: attestation)
        }
    }

    /// Makes a key in place of the kept one, if any, and keeps its ID, as one not attested yet, unless a reset
    /// cancelled it meanwhile.
    private func newKey() async throws -> String {
        try Task.checkCancellation()
        try secrets.remove(key)
        let keyID = try await service.generateKey()
        try Task.checkCancellation()
        try save(.made(keyID: keyID))
        log.info("Made a key to attest")
        return keyID
    }

    // MARK: - The stored record

    private func storedRecord() throws -> Record? {
        guard let bytes = try secrets.load(key) else {
            log.debug("No key yet")
            return nil
        }
        return try Record(bytes)
    }

    private func save(_ record: Record) throws {
        try secrets.save(record.encoded(), to: key)
    }
}
