import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing

/// An install's App Attest proofs: each is the key's assertion over its own request's client data; the first attests a
/// new key, and the secret store keeps the key and its attestation, which each proof carries again beside its
/// assertion until the server knows the key; from then on each proof is the assertion alone; a reset forgets the key; a
/// device that can't attest gives none; and a secret store that can't be read never leads to a new key.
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

    /// The client data of another request, for the same server and login key.
    static let otherAssertionData = AttestationClientData.assertion(
        label: label,
        server: server,
        challenge: "challenge-2",
        loginKey: "login-key-1"
    )

    /// A proof the fake service numbers: key `key`, assertion `assertion`, and attestation `attestation`, if any.
    static func proof(key: Int, assertion: Int, attestation: Int? = nil) -> InstallAttestation.Proof {
        InstallAttestation.Proof(
            keyID: "key-\(key)",
            assertion: Data("assertion-\(assertion)".utf8),
            attestation: attestation.map { Data("attestation-\($0)".utf8) }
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
    @Test func theFirstProofAttestsANewKeyAndAssertsOverItsRequestWithIt() async throws {
        let attestation = makeAttestation()

        let proof = try await proof(from: attestation)

        #expect(proof == Self.proof(key: 1, assertion: 1, attestation: 1))
        #expect(service.calls == [
            .generateKey,
            .attestKey(keyID: "key-1", clientDataHash: Self.attestationData("key-1").hash),
            .generateAssertion(keyID: "key-1", clientDataHash: assertionData.hash)
        ])
    }

    @Test func untilTheServerKnowsTheKeyEachProofCarriesTheKeptAttestationBesideItsOwnAssertion() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)

        let second = try await attestation.proof(
            attestationData: { Self.attestationData($0) },
            assertionData: Self.otherAssertionData
        )

        #expect(second == Self.proof(key: 1, assertion: 2, attestation: 1))
        #expect(service.calls.last == .generateAssertion(keyID: "key-1", clientDataHash: Self.otherAssertionData.hash))
        #expect(keysMade == 1)
        #expect(attestationsAsked == 1)
    }

    @Test func theKeyAndItsAttestationAreKeptInTheSecretStoreForTheNextLaunch() async throws {
        _ = try await proof(from: makeAttestation())

        let relaunched = makeAttestation()
        let proof = try await proof(from: relaunched)

        #expect(proof == Self.proof(key: 1, assertion: 2, attestation: 1))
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
        #expect(proof == Self.proof(key: 2, assertion: 2, attestation: 2))
        #expect(service.calls.suffix(3) == [
            .generateKey,
            .attestKey(
                keyID: "key-2",
                clientDataHash: AttestationClientData.attestation(
                    label: "example-attest-v2",
                    server: Self.server,
                    keyID: "key-2"
                ).hash
            ),
            .generateAssertion(keyID: "key-2", clientDataHash: assertionData.hash)
        ])
    }

    @Test func onceTheServerKnowsTheKeyEachProofIsTheAssertionAlone() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)

        try await attestation.serverKnowsKey("key-1")
        let first = try await proof(from: attestation)
        let second = try await proof(from: attestation)

        #expect(first == Self.proof(key: 1, assertion: 2))
        #expect(second == Self.proof(key: 1, assertion: 3))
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

        #expect(proof == Self.proof(key: 1, assertion: 2))
    }

    @Test func theServerKnowingAKeyBeforeAnyIsMadeChangesNothing() async throws {
        let attestation = makeAttestation()

        try await attestation.serverKnowsKey("key-1")
        let proof = try await proof(from: attestation)

        #expect(proof == Self.proof(key: 1, assertion: 1, attestation: 1))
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
        #expect(second == Self.proof(key: 2, assertion: 2, attestation: 2))
        #expect(next == Self.proof(key: 2, assertion: 3, attestation: 2))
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

        let proofs = [try await first, try await second].compactMap(\.self)
        // Each asserts over its own request; which of the two signs first is the actor's choice.
        #expect(proofs.map(\.keyID) == ["key-1", "key-1"])
        #expect(proofs.map(\.attestation) == Array(repeating: Data("attestation-1".utf8), count: 2))
        #expect(Set(proofs.map(\.assertion)) == [Data("assertion-1".utf8), Data("assertion-2".utf8)])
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

        #expect(proof == Self.proof(key: 2, assertion: 2, attestation: 2))
        #expect(service.calls.suffix(3) == [
            .generateKey,
            .attestKey(keyID: "key-2", clientDataHash: Self.attestationData("key-2").hash),
            .generateAssertion(keyID: "key-2", clientDataHash: assertionData.hash)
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
        let afterReset = try #require(try await second.value)
        #expect(afterReset.attestation == Data("attestation-1".utf8))
        try await attestation.serverKnowsKey(afterReset.keyID)
        let relaunched = try await proof(from: makeAttestation())
        #expect(relaunched == InstallAttestation.Proof(keyID: afterReset.keyID, assertion: Data("assertion-2".utf8)))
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

        let proofs = [try await second.value, try await third.value].compactMap(\.self)
        // Both carry key-2, the first key attested; which of the two signs first is the actor's choice.
        #expect(proofs.map(\.keyID) == ["key-2", "key-2"])
        #expect(proofs.map(\.attestation) == Array(repeating: Data("attestation-1".utf8), count: 2))
        #expect(Set(proofs.map(\.assertion)) == [Data("assertion-1".utf8), Data("assertion-2".utf8)])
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

        #expect(proof == Self.proof(key: 2, assertion: 2, attestation: 2))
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
        #expect(proof == Self.proof(key: 1, assertion: 2))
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
        #expect(proof == Self.proof(key: 2, assertion: 2, attestation: 2))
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
