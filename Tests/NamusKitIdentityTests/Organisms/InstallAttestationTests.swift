import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing

/// An install's App Attest proofs: the first attests a new key, and the secret store keeps the key and its attestation,
/// which each proof gives again until the server knows the key; from then on each proof is an assertion; a reset
/// forgets the key; a device that can't attest gives none; and a secret store that can't be read never leads to a new
/// key.
@Suite(.timeLimit(.minutes(1))) struct InstallAttestationTests {
    static let label = "example-attest-v1"
    static let server = "wss://relay.example"

    let service = FakeAppAttest()
    let secrets = InMemorySecretStore()
    let assertionData = AttestationClientData.assertion(
        label: label,
        server: server,
        challenge: "challenge-1",
        loginKey: "login-key-1"
    )

    static func attestationData(_ keyID: String) -> AttestationClientData {
        .attestation(label: label, server: server, keyID: keyID)
    }

    func makeAttestation(secrets: (any SecretStore)? = nil, key: String? = nil) -> InstallAttestation {
        if let key {
            InstallAttestation(service: service, secrets: secrets ?? self.secrets, key: key)
        } else {
            InstallAttestation(service: service, secrets: secrets ?? self.secrets)
        }
    }

    func proof(from attestation: InstallAttestation) async throws -> InstallAttestation.Proof? {
        try await attestation.proof(
            attestationData: { .attestation(label: Self.label, server: Self.server, keyID: $0) },
            assertionData: assertionData
        )
    }

    var keysMade: Int {
        service.calls.count { $0 == .generateKey }
    }

    /// How many times Apple was asked to attest a key.
    var attestationsAsked: Int {
        service.calls.count { call in
            guard case .attestKey = call else { return false }
            return true
        }
    }
}

// MARK: - The first proof, and the ones after

extension InstallAttestationTests {
    @Test func theFirstProofMakesAKeyAndAttestsIt() async throws {
        let attestation = makeAttestation()

        let proof = try await proof(from: attestation)

        #expect(proof == .attestation(keyID: "key-1", data: Data("attestation-1".utf8)))
        #expect(service.calls == [
            .generateKey,
            .attestKey(keyID: "key-1", clientDataHash: Self.attestationData("key-1").hash)
        ])
    }

    @Test func untilTheServerKnowsTheKeyEachProofGivesTheKeptAttestation() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)

        let second = try await proof(from: attestation)

        #expect(second == .attestation(keyID: "key-1", data: Data("attestation-1".utf8)))
        #expect(keysMade == 1)
        #expect(attestationsAsked == 1)
    }

    @Test func theKeyAndItsAttestationAreKeptInTheSecretStoreForTheNextLaunch() async throws {
        _ = try await proof(from: makeAttestation())

        let relaunched = makeAttestation()
        let proof = try await proof(from: relaunched)

        #expect(proof == .attestation(keyID: "key-1", data: Data("attestation-1".utf8)))
        #expect(keysMade == 1)
        #expect(attestationsAsked == 1)
    }

    @Test func aKeptAttestationOverOtherClientDataGivesWayToANewKey() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)

        let proof = try await attestation.proof(
            attestationData: { .attestation(label: "example-attest-v2", server: Self.server, keyID: $0) },
            assertionData: assertionData
        )

        // A key is attested once, so the kept attestation is the only one key-1 will have.
        #expect(proof == .attestation(keyID: "key-2", data: Data("attestation-2".utf8)))
        #expect(service.calls.suffix(2) == [
            .generateKey,
            .attestKey(
                keyID: "key-2",
                clientDataHash: AttestationClientData.attestation(
                    label: "example-attest-v2",
                    server: Self.server,
                    keyID: "key-2"
                ).hash
            )
        ])
    }

    @Test func onceTheServerKnowsTheKeyEachProofIsAnAssertion() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)

        try await attestation.serverKnowsKey("key-1")
        let first = try await proof(from: attestation)
        let second = try await proof(from: attestation)

        #expect(first == .assertion(keyID: "key-1", data: Data("assertion-1".utf8)))
        #expect(second == .assertion(keyID: "key-1", data: Data("assertion-2".utf8)))
        #expect(service.calls.suffix(2) == [
            .generateAssertion(keyID: "key-1", clientDataHash: assertionData.hash),
            .generateAssertion(keyID: "key-1", clientDataHash: assertionData.hash)
        ])
        #expect(keysMade == 1)
    }

    @Test func thatTheServerKnowsTheKeyIsKeptForTheNextLaunch() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")

        let proof = try await proof(from: makeAttestation())

        #expect(proof == .assertion(keyID: "key-1", data: Data("assertion-1".utf8)))
    }

    @Test func theServerKnowingAKeyBeforeAnyIsMadeChangesNothing() async throws {
        let attestation = makeAttestation()

        try await attestation.serverKnowsKey("key-1")
        let proof = try await proof(from: attestation)

        #expect(proof == .attestation(keyID: "key-1", data: Data("attestation-1".utf8)))
    }

    @Test func theServerKnowingAKeyThatGaveWayToAnotherChangesNothing() async throws {
        let attestation = makeAttestation()
        let first = try #require(try await proof(from: attestation))
        // While the login with the first proof is out, a reset makes the next proof attest another key.
        try await attestation.reset()
        let second = try await proof(from: attestation)

        try await attestation.serverKnowsKey(first.keyID)
        let next = try await proof(from: attestation)

        #expect(first.keyID == "key-1")
        #expect(second == .attestation(keyID: "key-2", data: Data("attestation-2".utf8)))
        #expect(next == second)
    }

    @Test func proofsAskedForAtOnceShareOneNewKeyAndOneAttestation() async throws {
        let held = HeldAppAttest(service)
        let attestation = InstallAttestation(service: held, secrets: secrets)

        async let first = proof(from: attestation)
        #expect(await eventually { held.callsHeld(.generateKey) == 1 })
        async let second = proof(from: attestation)
        // Each proof asks whether the device can attest, then decides at once whether to make a key.
        #expect(await eventually { held.supportChecks == 2 })
        held.release(.generateKey)

        let proofs = [try await first, try await second]
        #expect(proofs == Array(repeating: .attestation(keyID: "key-1", data: Data("attestation-1".utf8)), count: 2))
        #expect(keysMade == 1)
        #expect(attestationsAsked == 1)
    }
}

// MARK: - Reset, devices that can't attest, and stores that fail

extension InstallAttestationTests {
    @Test func afterAResetTheNextProofAttestsANewKey() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")

        try await attestation.reset()
        let proof = try await proof(from: attestation)

        #expect(proof == .attestation(keyID: "key-2", data: Data("attestation-2".utf8)))
        #expect(service.calls.suffix(2) == [
            .generateKey,
            .attestKey(keyID: "key-2", clientDataHash: Self.attestationData("key-2").hash)
        ])
    }

    @Test func aResetWhileAKeyIsBeingMadeForgetsItAndTheNextProofMakesItsOwn() async throws {
        let held = HeldAppAttest(service)
        let attestation = InstallAttestation(service: held, secrets: secrets)
        let first = Task { try await proof(from: attestation) }
        #expect(await eventually { held.callsHeld(.generateKey) == 1 })

        try await attestation.reset()
        let second = Task { try await proof(from: attestation) }
        #expect(await eventually { held.callsHeld(.generateKey) == 2 })
        held.release(.generateKey)

        await #expect(throws: CancellationError.self) { try await first.value }
        guard case .attestation(let keyID, _)? = try await second.value else {
            Issue.record("The proof after the reset isn't an attestation")
            return
        }
        try await attestation.serverKnowsKey(keyID)
        let relaunched = try await proof(from: makeAttestation())
        #expect(relaunched == .assertion(keyID: keyID, data: Data("assertion-1".utf8)))
        #expect(keysMade == 2)
    }

    @Test func aForgottenKeyMadeLateLeavesTheNextProofWaitingForTheOneAfterTheReset() async throws {
        let held = HeldAppAttest(service)
        let attestation = InstallAttestation(service: held, secrets: secrets)
        let first = Task { try await proof(from: attestation) }
        #expect(await eventually { held.callsHeld(.generateKey) == 1 })
        try await attestation.reset()
        let second = Task { try await proof(from: attestation) }
        #expect(await eventually { held.callsHeld(.generateKey) == 2 })

        // The key the reset forgot is made, key-1, while the second proof's key is still held.
        held.release(.generateKey, first: 1)
        await #expect(throws: CancellationError.self) { try await first.value }
        let third = Task { try await proof(from: attestation) }
        #expect(await eventually { held.supportChecks == 3 })
        held.release(.generateKey)

        let key2 = InstallAttestation.Proof.attestation(keyID: "key-2", data: Data("attestation-1".utf8))
        #expect(try await second.value == key2)
        #expect(try await third.value == key2)
        #expect(keysMade == 2)
    }

    @Test func theRecordIsTheFormatItsDocumentationGives() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        let attested = secrets.load("install-attestation.key-id")
        try await attestation.serverKnowsKey("key-1")
        let known = secrets.load("install-attestation.key-id")

        let hash = [UInt8](Self.attestationData("key-1").hash)
        let attestationBytes = [0, 0, 0, 13] + [UInt8]("attestation-1".utf8)
        #expect(attested == Self.record([1, 2, 0, 5], keyID: "key-1", [32] + hash + attestationBytes))
        #expect(known == Self.record([1, 1, 0, 5], keyID: "key-1"))
    }

    @Test func aResetIsKeptForTheNextLaunch() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")
        try await attestation.reset()

        let proof = try await proof(from: makeAttestation())

        #expect(proof == .attestation(keyID: "key-2", data: Data("attestation-2".utf8)))
    }

    @Test func aDeviceThatCantAttestGivesNoProofEvenWhileTheStoreCantBeRead() async throws {
        service.isSupported = false
        let secrets = FaultInjectingSecretStore()
        secrets.fail(with: CoreError.deviceLocked)

        let proof = try await proof(from: makeAttestation(secrets: secrets))

        #expect(proof == nil)
        #expect(service.calls.isEmpty)
    }

    @Test func aStoreThatCantBeReadThrowsAndNoNewKeyIsMade() async throws {
        let secrets = FaultInjectingSecretStore()
        let attestation = makeAttestation(secrets: secrets)
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")

        secrets.fail([.load], with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await proof(from: attestation) }
        #expect(keysMade == 1)

        secrets.stopFailing()
        let proof = try await proof(from: attestation)
        #expect(proof == .assertion(keyID: "key-1", data: Data("assertion-1".utf8)))
        #expect(keysMade == 1)
    }

    /// A stored record's bytes: `head`, the UTF-8 of `keyID`, then `tail`.
    static func record(_ head: [UInt8], keyID: String = "", _ tail: [UInt8] = []) -> Data {
        Data(head) + Data(keyID.utf8) + Data(tail)
    }

    /// Records that don't parse: empty, cut short, with no key ID, a key ID longer or shorter than its length, a
    /// state this version doesn't know, a key ID that isn't UTF-8, an attested key with no attestation, and a newer
    /// format.
    static let unreadableRecords: [(Data, IdentityError)] = [
        (record([]), .malformedStoredData),
        (record([1, 0]), .malformedStoredData),
        (record([1, 0, 0, 0]), .malformedStoredData),
        (record([1, 0, 0, 6], keyID: "key-9"), .malformedStoredData),
        (record([1, 1, 0, 5], keyID: "key-9", [0]), .malformedStoredData),
        (record([1, 3, 0, 5], keyID: "key-9"), .malformedStoredData),
        (record([1, 0, 0, 1, 0xFF]), .malformedStoredData),
        (record([1, 2, 0, 5], keyID: "key-9", [32] + [UInt8](repeating: 0, count: 32)), .malformedStoredData),
        (record([2, 1, 0, 5], keyID: "key-9"), .unsupportedVersion)
    ]

    @Test(arguments: InstallAttestationTests.unreadableRecords)
    func aStoredKeyIDThatCantBeReadThrowsAndStays(record: Data, error: IdentityError) async throws {
        secrets.save(record, to: "attestation")
        let attestation = makeAttestation(key: "attestation")

        await #expect(throws: error) { try await proof(from: attestation) }

        #expect(service.calls.isEmpty)
        #expect(secrets.load("attestation") == record)
    }
}

// MARK: - The data wipe

extension InstallAttestationTests {
    @Test func itsWipeStepIsNamedAfterItsKeyAndRunsInTheFinishPhase() {
        let steps = [makeAttestation().wipeStep(), makeAttestation(key: "second-server.key-id").wipeStep()]

        #expect(steps.map(\.id) == [
            "install-attestation:install-attestation.key-id",
            "install-attestation:second-server.key-id"
        ])
        #expect(steps.map(\.phase) == [.finish, .finish])
    }

    @Test func aWipeForgetsTheKeySoTheNextLaunchAttestsANewOne() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")
        let wipe = DataWipe(steps: [attestation.wipeStep()], journal: InMemoryKeyValueStore())

        let first = await wipe.run()
        let second = await wipe.run()

        #expect(first.succeeded == ["install-attestation:install-attestation.key-id"])
        #expect(second.isComplete)
        #expect(secrets.load("install-attestation.key-id") == nil)
        let proof = try await proof(from: makeAttestation())
        #expect(proof == .attestation(keyID: "key-2", data: Data("attestation-2".utf8)))
    }

    @Test func aWipeWhileTheStoreIsLockedStaysPendingAndForgetsTheKeyOnceItsUnlocked() async throws {
        let locking = FaultInjectingSecretStore(secrets)
        let attestation = makeAttestation(secrets: locking)
        _ = try await proof(from: attestation)
        let wipe = DataWipe(steps: [attestation.wipeStep()], journal: InMemoryKeyValueStore())

        locking.fail([.remove], with: CoreError.deviceLocked)
        let locked = await wipe.run()
        #expect(locked.failures.first?.error as? CoreError == .deviceLocked)
        #expect(wipe.isPending)

        locking.stopFailing()
        let resumed = await wipe.resume()
        #expect(resumed.isComplete)
        #expect(secrets.load("install-attestation.key-id") == nil)
    }
}
