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
/// // Send the proof with the login. Once the server says it accepted an attestation:
/// try await attestation.serverKnowsKey()
/// ```
///
/// The first ``proof(attestationData:assertionData:)`` makes a key in the device's secure hardware, keeps its ID in
/// the secret store, and gives an ``Proof/attestation(keyID:data:)``: Apple's statement that the key belongs to this
/// app on a real device. Each proof gives an attestation of that key again until the app calls ``serverKnowsKey()``,
/// once the server has accepted one; from then on each proof is an ``Proof/assertion(keyID:data:)``, the key's
/// signature, which is quick and needs no trip to Apple. When the server answers that it doesn't know the key, call
/// ``reset()``, and the next proof attests a new one. Call it too when the device's service says the key is invalid,
/// as DeviceCheck's `DCError.invalidKey` does for an app that was deleted and installed again, whose secret store
/// still holds the old key's ID. The key ID and whether the server knows it are kept in the secret store, so they
/// last from one launch to the next.
///
/// Attesting goes to Apple's servers and takes a while, so ask for the first proof early, ahead of the login that
/// needs it. A device that can't attest, such as a simulator or a Mac, gives no proof: the proof is nil, never an
/// error, and the app goes on without one. When the secret store can't be read, as a keychain before the device's
/// first unlock, a proof throws the secret store's error and never makes a new key over the one it couldn't read.
/// Proofs asked for at once, before there's a key, share one new key.
///
/// The record under `key` is a format byte, 1, then 0 while the server doesn't know the key or 1 once it does, then
/// the key ID in UTF-8. A record that doesn't parse throws ``IdentityError/malformedStoredData``, or
/// ``IdentityError/unsupportedVersion`` if its first byte isn't 1, and stays until ``reset()``.
///
/// One server keeps track of the keys it knows, so use one attestation for each server that checks them, each under
/// its own `key`.
public actor InstallAttestation {
    /// A proof for a server to check against the client data it builds itself.
    public enum Proof: Sendable, Equatable {
        /// An attestation of the key named `keyID`, for a server that doesn't know the key yet: Apple's attestation
        /// object, which the server checks with Apple's root certificate and then keeps the key from.
        case attestation(keyID: String, data: Data)
        /// An assertion by the key named `keyID`, which the server knows: the key's signature over the client data.
        case assertion(keyID: String, data: Data)
    }

    private let service: any AppAttestService
    private let secrets: any SecretStore
    private let key: String
    private let log: Log
    /// The key being made and stored, which every proof that needs a key meanwhile waits for, until a reset cancels it.
    private var keyBeingMade: Task<String, any Error>?

    /// Creates an attestation that keeps its key ID in `secrets`.
    ///
    /// - Parameters:
    ///   - service: The device's App Attest service; the system's by default.
    ///   - secrets: Where the key ID is kept, such as the keychain.
    ///   - key: The secret key the key ID is kept under, one for each server that checks proofs.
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

    /// A proof of this install for a server: an attestation of the key while the server doesn't know it, an
    /// assertion once it does, or nil on a device that can't attest.
    ///
    /// - Parameters:
    ///   - attestationData: The client data of an attestation of the key with the given ID, for the server.
    ///   - assertionData: The client data of an assertion, for this login.
    /// - Returns: The proof, or nil if the device can't attest.
    /// - Throws: The secret store's error, ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if the stored key ID can't be read, the service's error, such as
    ///   DeviceCheck's `DCError`, or `CancellationError` if ``reset()`` forgot the key while it was being made.
    public func proof(
        attestationData: @Sendable (_ keyID: String) -> AttestationClientData,
        assertionData: AttestationClientData
    ) async throws -> Proof? {
        guard service.isSupported else {
            log.notice("This device can't attest: going on without a proof")
            return nil
        }
        do {
            switch try storedRecord() {
            case .known(let keyID)?:
                let data = try await service.generateAssertion(keyID, clientDataHash: assertionData.hash)
                log.info("Signed an assertion with the key the server knows")
                return .assertion(keyID: keyID, data: data)
            case .made(let keyID)?:
                return try await attest(keyID, over: attestationData(keyID))
            case nil:
                let keyID = try await makeKey()
                return try await attest(keyID, over: attestationData(keyID))
            }
        } catch {
            log.error("Couldn't make a proof: \(error)")
            throw error
        }
    }

    /// Records that the server accepted an attestation of the key, so each proof from now on is an assertion. It does
    /// nothing before a key is made.
    ///
    /// - Throws: The secret store's error, or ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if the stored key ID can't be read.
    public func serverKnowsKey() throws {
        do {
            switch try storedRecord() {
            case .made(let keyID)?:
                try save(.known(keyID: keyID))
                log.info("The server knows the key: proofs are assertions from now on")
            case .known?:
                log.debug("The server already knew the key")
            case nil:
                log.warning("No key yet for the server to know: the next proof attests a new one")
            }
        } catch {
            log.error("Couldn't record that the server knows the key: \(error)")
            throw error
        }
    }

    /// Forgets the key, so the next proof attests a new one. Call it when the server doesn't know the key, or the
    /// device's service says it's invalid.
    ///
    /// A key being made meanwhile is forgotten too, never kept: the proofs waiting for it throw `CancellationError`,
    /// and a proof asked for after the reset makes a key of its own.
    ///
    /// - Throws: The secret store's error.
    public func reset() throws {
        keyBeingMade?.cancel()
        keyBeingMade = nil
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

    // MARK: - Keys

    /// Makes a key, or waits for the one being made: proofs that find no key while one is being made share it, as the
    /// secret store doesn't hold it yet.
    private func makeKey() async throws -> String {
        if let keyBeingMade {
            log.debug("Waiting for the key being made")
            return try await keyBeingMade.value
        }
        let making = Task { try await self.storeNewKey() }
        keyBeingMade = making
        defer {
            if keyBeingMade == making { keyBeingMade = nil }
        }
        return try await making.value
    }

    /// Makes a key and keeps its ID, as one the server doesn't know yet, unless a reset cancelled it while it was made.
    private func storeNewKey() async throws -> String {
        let keyID = try await service.generateKey()
        try Task.checkCancellation()
        try save(.made(keyID: keyID))
        log.info("Made a key to attest")
        return keyID
    }

    private func attest(_ keyID: String, over clientData: AttestationClientData) async throws -> Proof {
        let data = try await service.attestKey(keyID, clientDataHash: clientData.hash)
        log.info("Attested the key")
        return .attestation(keyID: keyID, data: data)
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
        try secrets.save(record.bytes, to: key)
    }
}

extension InstallAttestation {
    /// The key ID an attestation keeps, and whether the server knows the key.
    private enum Record {
        case made(keyID: String)
        case known(keyID: String)

        private static let format: UInt8 = 1

        init(_ bytes: Data) throws(IdentityError) {
            guard let format = bytes.first else { throw .malformedStoredData }
            guard format == Self.format else { throw .unsupportedVersion }
            let bytes = Array(bytes)
            guard bytes.count > 2,
                  let keyID = String(validating: bytes[2...], as: UTF8.self) else { throw .malformedStoredData }
            switch bytes[1] {
            case 0: self = .made(keyID: keyID)
            case 1: self = .known(keyID: keyID)
            default: throw .malformedStoredData
            }
        }

        var bytes: Data {
            switch self {
            case .made(let keyID): Data([Self.format, 0]) + Data(keyID.utf8)
            case .known(let keyID): Data([Self.format, 1]) + Data(keyID.utf8)
            }
        }
    }
}
