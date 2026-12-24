import Foundation
import NamusKitCore
import NamusKitWire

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
/// The first ``proof(attestationData:assertionData:)`` makes a key in the device's secure hardware, has Apple attest
/// it, keeps the key's ID and the attestation in the secret store, and gives an ``Proof/attestation(keyID:data:)``:
/// Apple's statement that the key belongs to this app on a real device. Apple attests a key once, so until the app
/// calls ``serverKnowsKey()``, once the server has accepted the attestation, each proof gives the kept one again,
/// with no trip to Apple. From then on each proof is an ``Proof/assertion(keyID:data:)``, the key's signature, which
/// is quick too. When the server answers that it doesn't know the key, call ``reset()``, and the next proof attests a
/// new one. Call it too when the device's service says the key is invalid, as DeviceCheck's `DCError.invalidKey`
/// does for an app that was deleted and installed again, whose secret store still holds the old key's ID. The key,
/// its attestation and whether the server knows it are kept in the secret store, so they last from one launch to the
/// next.
///
/// A kept attestation is over the client data `attestationData` gave for the key then, so give the same client data
/// for one key each time, as ``AttestationClientData/attestation(label:server:keyID:)`` does. Client data that
/// changes, such as one with a new challenge in it, can't use the kept attestation: the proof attests a new key.
///
/// Attesting goes to Apple's servers and takes a while, so ask for the first proof early, ahead of the login that
/// needs it: the login's proof is then the kept attestation. A device that can't attest, such as a simulator or a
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
    /// The key being made, attested and kept, which every proof meanwhile waits for, until a reset cancels it.
    private var attesting: Task<Proof, any Error>?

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
    ///   - attestationData: The client data of an attestation of the key with the given ID, for the server: the same
    ///     each time for one key.
    ///   - assertionData: The client data of an assertion, for this login.
    /// - Returns: The proof, or nil if the device can't attest.
    /// - Throws: The secret store's error, ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if the stored record can't be read, the service's
    ///   ``AppAttestError``, or `CancellationError` if ``reset()`` forgot the key while it was being attested.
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

    /// Records that the server accepted an attestation of the key, so each proof from now on is an assertion. It does
    /// nothing before a key is made.
    ///
    /// - Throws: The secret store's error, or ``IdentityError/malformedStoredData`` or
    ///   ``IdentityError/unsupportedVersion`` if the stored key ID can't be read.
    public func serverKnowsKey() throws {
        do {
            switch try storedRecord() {
            case .attested(let keyID, _, _)?, .made(let keyID)?:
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
        if let attesting {
            log.debug("Waiting for the key being attested")
            _ = try await attesting.value
        }
        switch try storedRecord() {
        case .known(let keyID)?:
            let data = try await service.generateAssertion(keyID, clientDataHash: assertionData.hash)
            log.info("Signed an assertion with the key the server knows")
            return .assertion(keyID: keyID, data: data)
        case .attested(let keyID, let attestation, let clientDataHash)?
            where attestationData(keyID).hash == clientDataHash:
            log.info("Gave the kept attestation again: the server doesn't know the key yet")
            return .attestation(keyID: keyID, data: attestation)
        case .attested?:
            log.warning("The kept attestation is over other client data: attesting a new key")
            return try await attest(nil, over: attestationData)
        case .made(let keyID)?:
            return try await attest(keyID, over: attestationData)
        case nil:
            return try await attest(nil, over: attestationData)
        }
    }

    // MARK: - Keys

    /// Attests the key named `keyID`, or a new one, and keeps it with its attestation, in a task the proofs asked for
    /// meanwhile wait for, as the secret store doesn't hold the attestation yet.
    private func attest(
        _ keyID: String?,
        over attestationData: @escaping @Sendable (String) -> AttestationClientData
    ) async throws -> Proof {
        let task = Task { try await self.attestAndKeep(keyID, over: attestationData) }
        attesting = task
        defer {
            if attesting == task { attesting = nil }
        }
        return try await task.value
    }

    /// Makes a key unless there's one, attests it and keeps it with its attestation, as a key the server doesn't know
    /// yet, unless a reset cancelled it meanwhile.
    private func attestAndKeep(
        _ keptKeyID: String?,
        over attestationData: @Sendable (String) -> AttestationClientData
    ) async throws -> Proof {
        let keyID: String
        if let keptKeyID {
            keyID = keptKeyID
        } else {
            keyID = try await newKey()
        }
        let clientDataHash = attestationData(keyID).hash
        let attestation = try await service.attestKey(keyID, clientDataHash: clientDataHash)
        try Task.checkCancellation()
        try save(.attested(keyID: keyID, attestation: attestation, clientDataHash: clientDataHash))
        log.info("Attested the key")
        return .attestation(keyID: keyID, data: attestation)
    }

    /// Makes a key and keeps its ID, as one not attested yet, unless a reset cancelled it while it was made.
    private func newKey() async throws -> String {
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

extension InstallAttestation {
    /// The key an attestation keeps, its attestation while the server doesn't know it, and whether the server does.
    private enum Record {
        case made(keyID: String)
        case attested(keyID: String, attestation: Data, clientDataHash: Data)
        case known(keyID: String)

        private static let format: UInt8 = 1

        init(_ bytes: Data) throws(IdentityError) {
            var reader = ByteReader(bytes)
            guard let format = try? reader.read(UInt8.self) else { throw .malformedStoredData }
            guard format == Self.format else { throw .unsupportedVersion }
            guard let record = try? Self.read(&reader), record.keyID.isEmpty == false else {
                throw .malformedStoredData
            }
            self = record
        }

        /// The record after the format byte, or nil for a state this version doesn't know.
        private static func read(_ reader: inout ByteReader) throws(WireError) -> Self? {
            let state = try reader.read(UInt8.self)
            let keyID = try reader.readString(lengthPrefix: .uint16)
            let record: Self?
            switch state {
            case 0:
                record = .made(keyID: keyID)
            case 1:
                record = .known(keyID: keyID)
            case 2:
                let clientDataHash = try reader.readBytes(lengthPrefix: .uint8)
                let attestation = try reader.readBytes(lengthPrefix: .uint32)
                record = .attested(keyID: keyID, attestation: attestation, clientDataHash: clientDataHash)
            default:
                record = nil
            }
            try reader.expectEnd()
            return record
        }

        /// The key's ID.
        var keyID: String {
            switch self {
            case .made(let keyID), .attested(let keyID, _, _), .known(let keyID): keyID
            }
        }

        func encoded() throws(WireError) -> Data {
            var writer = ByteWriter()
            writer.write(Self.format)
            switch self {
            case .made(let keyID):
                writer.write(UInt8(0))
                try writer.write(keyID, lengthPrefix: .uint16)
            case .attested(let keyID, let attestation, let clientDataHash):
                writer.write(UInt8(2))
                try writer.write(keyID, lengthPrefix: .uint16)
                try writer.write(clientDataHash, lengthPrefix: .uint8)
                try writer.write(attestation, lengthPrefix: .uint32)
            case .known(let keyID):
                writer.write(UInt8(1))
                try writer.write(keyID, lengthPrefix: .uint16)
            }
            return writer.data
        }
    }
}
