import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing

/// What an ``InstallAttestation`` writes under "identity.install-attestation": what it makes, attests, asserts and
/// forgets, and what fails; never a key ID, a proof, or the client data a proof is over, in any form.
extension LogCoverageTests {
    static let attestationCategory = "identity.install-attestation"

    /// The key IDs and proofs the service gives: each holds "alice", so a log that shows one as text fails too.
    static let attestationKeyIDs = ["alice-key-1", "alice-key-2"]
    static let attestationProofs = [Data("alice-attestation-1".utf8), Data("alice-attestation-2".utf8)]
    static let assertionProofs = [Data("alice-assertion-1".utf8)]

    /// The client data of alice's login, and of an attestation of each key.
    static let assertionClientData = AttestationClientData.assertion(
        label: "example-attest-v1",
        server: "wss://relay.example",
        challenge: "alice-challenge",
        loginKey: "alice-login-key"
    )

    static func attestationClientData(_ keyID: String) -> AttestationClientData {
        .attestation(label: "example-attest-v1", server: "wss://relay.example", keyID: keyID)
    }

    func makeAttestationService() -> FakeAppAttest {
        FakeAppAttest(
            keyIDs: Self.attestationKeyIDs,
            attestations: Self.attestationProofs,
            assertions: Self.assertionProofs
        )
    }

    func proof(from attestation: InstallAttestation) async throws -> InstallAttestation.Proof? {
        try await attestation.proof(
            attestationData: { Self.attestationClientData($0) },
            assertionData: Self.assertionClientData
        )
    }

    /// Expects nothing personal in the log, and no key ID, proof or client-data hash: not as text, not redacted, and
    /// not in any ``encodedForms(of:)``.
    func expectNoAttestationSecrets(sourceLocation: SourceLocation = #_sourceLocation) {
        expectNothingPersonal(sourceLocation: sourceLocation)
        let proofs = Self.attestationProofs + Self.assertionProofs
        let clientData = [Self.assertionClientData] + Self.attestationKeyIDs.map(Self.attestationClientData)
        let hashes = clientData.map(\.hash)
        let hidden = Self.attestationKeyIDs.map { token($0) }
            + proofs.map { token($0) }
            + (proofs + hashes).flatMap(Self.encodedForms(of:))
        for entry in sink.entries {
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }

    // MARK: Making, attesting, asserting and forgetting

    @Test func anAttestationLogsWhatItMakesAttestsAssertsAndForgets() async throws {
        let attestation = InstallAttestation(service: makeAttestationService(), secrets: secrets, log: log)
        _ = try await proof(from: attestation)
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("alice-key-1")
        try await attestation.serverKnowsKey("alice-key-1")
        _ = try await proof(from: attestation)
        try await attestation.reset()
        try await attestation.serverKnowsKey("alice-key-1")
        _ = try await proof(from: attestation)

        let category = Self.attestationCategory
        expectEntry(.debug, category, "No key yet")
        expectEntry(.info, category, "Made a key to attest")
        expectEntry(.info, category, "Attested the key")
        expectEntry(.info, category, "Gave the kept attestation again: the server doesn't know the key yet")
        expectEntry(.info, category, "The server knows the key: proofs are assertions from now on")
        expectEntry(.debug, category, "The server already knew the key")
        expectEntry(.info, category, "Signed an assertion with the key the server knows")
        expectEntry(.info, category, "Forgot the key: the next proof attests a new one")
        expectEntry(.debug, category, "The server knows a key this attestation no longer keeps: nothing changes")
        expectNoAttestationSecrets()
    }

    @Test func aKeptAttestationOverOtherClientDataIsAWarning() async throws {
        let attestation = InstallAttestation(service: makeAttestationService(), secrets: secrets, log: log)
        _ = try await proof(from: attestation)

        _ = try await attestation.proof(
            attestationData: { .attestation(label: "example-attest-v2", server: "wss://relay.example", keyID: $0) },
            assertionData: Self.assertionClientData
        )

        expectEntry(
            .warning,
            Self.attestationCategory,
            "The kept attestation is over other client data: attesting a new key"
        )
        expectNoAttestationSecrets()
    }

    @Test func aWipeLogsThatItForgotTheKey() async throws {
        let attestation = InstallAttestation(service: makeAttestationService(), secrets: secrets, log: log)
        _ = try await proof(from: attestation)
        let wipe = DataWipe(steps: [attestation.wipeStep()], journal: InMemoryKeyValueStore())

        #expect(await wipe.run().isComplete)

        expectEntry(.info, Self.attestationCategory, "Forgot the key: the next proof attests a new one")
        expectNoAttestationSecrets()
    }

    @Test func aDeviceThatCantAttestIsANotice() async throws {
        let service = makeAttestationService()
        service.isSupported = false
        let attestation = InstallAttestation(service: service, secrets: secrets, log: log)

        #expect(try await proof(from: attestation) == nil)

        expectEntry(.notice, Self.attestationCategory, "This device can't attest: going on without a proof")
        expectNothingPersonal()
    }

    // MARK: Apple's rules for keys

    @Test func aKeptKeyTheServiceDoesntHoldIsAWarningWhetherOrNotTheServerKnowsIt() async throws {
        let service = makeAttestationService()
        let attestation = InstallAttestation(service: service, secrets: secrets, log: log)
        _ = try await proof(from: attestation)
        service.fail(.generateAssertion, with: .invalidKey)
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("alice-key-2")
        service.fail(.generateAssertion, with: .invalidKey)

        _ = try await proof(from: attestation)

        let warning = "The service doesn't hold the kept key: attesting a new one"
        #expect(sink.entries.count { $0.level == .warning && $0.message == warning } == 2)
        expectNoAttestationSecrets()
    }

    @Test func whatAFailedAttestationDoesToTheKeyIsLogged() async throws {
        let service = makeAttestationService()
        let attestation = InstallAttestation(service: service, secrets: secrets, log: log)
        service.fail(.attestKey, with: .serverUnavailable)
        await #expect(throws: AppAttestError.serverUnavailable) { try await proof(from: attestation) }
        service.fail(.attestKey, with: .invalidKey, .failed(code: 0))
        await #expect(throws: AppAttestError.failed(code: 0)) { try await proof(from: attestation) }

        let category = Self.attestationCategory
        expectEntry(.debug, category, "Kept the key, to attest it again once Apple can be reached")
        expectEntry(.error, category, "Couldn't make a proof: AppAttestError.serverUnavailable")
        expectEntry(.warning, category, "The service called the kept key invalid: attesting a new one")
        expectEntry(.debug, category, "Forgot the key that couldn't be attested")
        expectEntry(.error, category, "Couldn't make a proof: AppAttestError.failed 0")
        expectNoAttestationSecrets()
    }

    // MARK: Failures

    @Test func anAttestationFailureIsAnError() async throws {
        let attestation = InstallAttestation(service: makeAttestationService(), secrets: secrets, log: log)
        _ = try await proof(from: attestation)
        secrets.isLocked = true
        await #expect(throws: TestSecretStore.Unavailable()) { try await proof(from: attestation) }
        await #expect(throws: TestSecretStore.Unavailable()) { try await attestation.serverKnowsKey("alice-key-1") }
        await #expect(throws: TestSecretStore.Unavailable()) { try await attestation.reset() }
        secrets.isLocked = false
        try secrets.save(Data([1, 2]) + Data("alice-key-1".utf8), to: "install-attestation.key-id")
        await #expect(throws: IdentityError.malformedStoredData) { try await proof(from: attestation) }

        let category = Self.attestationCategory
        let unavailable = "TestSecretStore.Unavailable"
        expectEntry(.error, category, "Couldn't make a proof: \(unavailable)")
        expectEntry(.error, category, "Couldn't record that the server knows the key: \(unavailable)")
        expectEntry(.error, category, "Couldn't forget the key: \(unavailable)")
        expectEntry(.error, category, "Couldn't make a proof: IdentityError.malformedStoredData")
        expectNoAttestationSecrets()
    }
}
