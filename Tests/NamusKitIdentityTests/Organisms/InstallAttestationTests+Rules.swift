import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing

/// Apple's rules for keys, which a proof applies so no app needs DeviceCheck's errors: a key the device doesn't hold
/// gives way to a new one, once; a key Apple can't be reached to attest is kept, to attest it later; a key that fails
/// to be attested in any other way is forgotten; and an assertion that fails in any other way keeps the key.
extension InstallAttestationTests {
    @Test func invalidKeyResetsAndAttestsAgain() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")
        // As after the app was deleted and installed again, with the secret store kept: the device holds no key-1.
        service.fail(.generateAssertion, with: .invalidKey)

        let proof = try await proof(from: attestation)

        #expect(proof == Self.proof(key: 2, assertion: 2, attestation: 2))
        #expect(service.calls.suffix(4) == [
            .generateAssertion(keyID: "key-1", clientDataHash: assertionData.hash),
            .generateKey,
            .attestKey(keyID: "key-2", clientDataHash: Self.attestationData("key-2").hash),
            .generateAssertion(keyID: "key-2", clientDataHash: assertionData.hash)
        ])
        try await attestation.serverKnowsKey(try #require(proof).keyID)
        let next = try await self.proof(from: makeAttestation())
        #expect(next == Self.proof(key: 2, assertion: 3))
    }

    @Test func aKeptAttestationsKeyTheDeviceDoesntHoldGivesWayToANewOne() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        // The server doesn't know key-1 yet, and the device no longer holds it.
        service.fail(.generateAssertion, with: .invalidKey)

        let proof = try await proof(from: attestation)

        #expect(proof == Self.proof(key: 2, assertion: 2, attestation: 2))
        #expect(service.calls.suffix(4) == [
            .generateAssertion(keyID: "key-1", clientDataHash: assertionData.hash),
            .generateKey,
            .attestKey(keyID: "key-2", clientDataHash: Self.attestationData("key-2").hash),
            .generateAssertion(keyID: "key-2", clientDataHash: assertionData.hash)
        ])
    }

    @Test func serverUnavailableKeepsTheKeyToAttestItLaterWithTheSameClientData() async throws {
        service.fail(.attestKey, with: .serverUnavailable)
        await #expect(throws: AppAttestError.serverUnavailable) { try await proof(from: makeAttestation()) }

        let proof = try await proof(from: makeAttestation())

        let hash = Self.attestationData("key-1").hash
        #expect(proof == Self.proof(key: 1, assertion: 1, attestation: 1))
        #expect(service.calls == [
            .generateKey,
            .attestKey(keyID: "key-1", clientDataHash: hash),
            .attestKey(keyID: "key-1", clientDataHash: hash),
            .generateAssertion(keyID: "key-1", clientDataHash: assertionData.hash)
        ])
    }

    @Test func aKeptKeyTheServiceCallsInvalidGivesWayToANewOne() async throws {
        let attestation = makeAttestation()
        service.fail(.attestKey, with: .serverUnavailable)
        await #expect(throws: AppAttestError.serverUnavailable) { try await proof(from: attestation) }
        // As when the app stopped after Apple attested key-1 but before it was kept: a key is attested once.
        service.fail(.attestKey, with: .invalidKey)

        let proof = try await proof(from: attestation)

        #expect(proof == Self.proof(key: 2, assertion: 1, attestation: 1))
        #expect(service.calls.suffix(4) == [
            .attestKey(keyID: "key-1", clientDataHash: Self.attestationData("key-1").hash),
            .generateKey,
            .attestKey(keyID: "key-2", clientDataHash: Self.attestationData("key-2").hash),
            .generateAssertion(keyID: "key-2", clientDataHash: assertionData.hash)
        ])
    }

    @Test func aNewKeyTheServiceCallsInvalidTooIsForgottenAndTheProofThrows() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")
        service.fail(.generateAssertion, with: .invalidKey)
        service.fail(.attestKey, with: .invalidKey)

        await #expect(throws: AppAttestError.invalidKey) { try await proof(from: attestation) }

        #expect(keysMade == 2)
        #expect(secrets.load("install-attestation.key-id") == nil)
        let next = try await proof(from: attestation)
        #expect(next == Self.proof(key: 3, assertion: 2, attestation: 2))
    }

    @Test func anyOtherAttestationFailureForgetsTheKey() async throws {
        let attestation = makeAttestation()
        service.fail(.attestKey, with: .failed(code: 0))

        await #expect(throws: AppAttestError.failed(code: 0)) { try await proof(from: attestation) }

        #expect(secrets.load("install-attestation.key-id") == nil)
        let next = try await proof(from: attestation)
        #expect(next == Self.proof(key: 2, assertion: 1, attestation: 1))
    }

    @Test func anAssertionThatFailsOtherwiseKeepsTheKey() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey("key-1")
        service.fail(.generateAssertion, with: .failed(code: 0))

        await #expect(throws: AppAttestError.failed(code: 0)) { try await proof(from: attestation) }

        let next = try await proof(from: attestation)
        #expect(next == Self.proof(key: 1, assertion: 2))
        #expect(keysMade == 1)
    }

    @Test func anAssertionThatFailsRightAfterTheKeyIsAttestedKeepsTheKeyAndItsAttestation() async throws {
        let attestation = makeAttestation()
        service.fail(.generateAssertion, with: .failed(code: 0))

        await #expect(throws: AppAttestError.failed(code: 0)) { try await proof(from: attestation) }

        let next = try await proof(from: attestation)
        #expect(next == Self.proof(key: 1, assertion: 1, attestation: 1))
        #expect(keysMade == 1)
        #expect(attestationsAsked == 1)
    }

    @Test func proofsAskedForAtOnceShareOneFailedAttestation() async throws {
        let held = HeldAppAttest(service)
        let attestation = InstallAttestation(service: held, secrets: secrets)
        service.fail(.attestKey, with: .serverUnavailable)

        let first = Task { try await proof(from: attestation) }
        #expect(await eventually { held.callsHeld(.generateKey) == 1 })
        let second = Task { try await proof(from: attestation) }
        #expect(await eventually { held.supportChecks == 2 })
        held.release(.generateKey)

        await #expect(throws: AppAttestError.serverUnavailable) { try await first.value }
        await #expect(throws: AppAttestError.serverUnavailable) { try await second.value }
        #expect(attestationsAsked == 1)
    }

    @Test func proofsAskedForAtOnceThatFindTheKnownKeyInvalidShareOneNewKey() async throws {
        let launched = makeAttestation()
        _ = try await proof(from: launched)
        try await launched.serverKnowsKey("key-1")
        // As after the app was deleted and installed again, with the secret store kept: the device holds no key-1.
        service.fail(.generateAssertion, with: .invalidKey, .invalidKey)
        let held = HeldAppAttest(service, holding: [.generateAssertion])
        let attestation = InstallAttestation(service: held, secrets: secrets)

        let first = Task { try await proof(from: attestation) }
        let second = Task { try await proof(from: attestation) }
        #expect(await eventually { held.callsHeld(.generateAssertion) == 2 })
        held.release(.generateAssertion)
        // Both find key-1 invalid; once key-2 is attested, both sign with it.
        #expect(await eventually { held.callsHeld(.generateAssertion) == 2 })
        held.release(.generateAssertion)

        let proofs = [try await first.value, try await second.value].compactMap(\.self)
        // Which of the two signs first is the actor's choice.
        #expect(proofs.map(\.keyID) == ["key-2", "key-2"])
        #expect(proofs.map(\.attestation) == Array(repeating: Data("attestation-2".utf8), count: 2))
        #expect(Set(proofs.map(\.assertion)) == [Data("assertion-2".utf8), Data("assertion-3".utf8)])
        // key-1 before, and key-2 for both proofs.
        #expect(keysMade == 2)
        #expect(attestationsAsked == 2)
    }
}
