import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Synchronization
import Testing

/// An install's App Attest proofs: the first attests a new key, which the secret store keeps; once the server knows
/// the key, each proof is an assertion; a reset forgets the key; a device that can't attest gives none; and a secret
/// store that can't be read never leads to a new key.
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

    @Test func untilTheServerKnowsTheKeyEachProofAttestsTheSameKeyAgain() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)

        let second = try await proof(from: attestation)

        #expect(second == .attestation(keyID: "key-1", data: Data("attestation-2".utf8)))
        #expect(keysMade == 1)
    }

    @Test func theKeyIDIsKeptInTheSecretStoreForTheNextLaunch() async throws {
        _ = try await proof(from: makeAttestation())

        let relaunched = makeAttestation()
        let proof = try await proof(from: relaunched)

        #expect(proof == .attestation(keyID: "key-1", data: Data("attestation-2".utf8)))
        #expect(keysMade == 1)
    }

    @Test func onceTheServerKnowsTheKeyEachProofIsAnAssertion() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)

        try await attestation.serverKnowsKey()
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
        try await attestation.serverKnowsKey()

        let proof = try await proof(from: makeAttestation())

        #expect(proof == .assertion(keyID: "key-1", data: Data("assertion-1".utf8)))
    }

    @Test func theServerKnowingAKeyBeforeAnyIsMadeChangesNothing() async throws {
        let attestation = makeAttestation()

        try await attestation.serverKnowsKey()
        let proof = try await proof(from: attestation)

        #expect(proof == .attestation(keyID: "key-1", data: Data("attestation-1".utf8)))
    }

    @Test func proofsAskedForAtOnceShareOneNewKey() async throws {
        let held = HeldAppAttest(service)
        let attestation = InstallAttestation(service: held, secrets: secrets)

        async let first = proof(from: attestation)
        #expect(await eventually { held.keysHeld == 1 })
        async let second = proof(from: attestation)
        // Each proof asks whether the device can attest, then decides at once whether to make a key.
        #expect(await eventually { held.supportChecks == 2 })
        held.releaseKeys()

        // The two go on in either order once the key is made, so which attestation each gets isn't fixed.
        let attestedKeyIDs = [try await first, try await second].map { proof -> String? in
            guard case .attestation(let keyID, _)? = proof else { return nil }
            return keyID
        }
        #expect(attestedKeyIDs == ["key-1", "key-1"])
        #expect(keysMade == 1)
    }
}

// MARK: - Reset, devices that can't attest, and stores that fail

extension InstallAttestationTests {
    @Test func afterAResetTheNextProofAttestsANewKey() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey()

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
        #expect(await eventually { held.keysHeld == 1 })

        try await attestation.reset()
        let second = Task { try await proof(from: attestation) }
        #expect(await eventually { held.keysHeld == 2 })
        held.releaseKeys()

        await #expect(throws: CancellationError.self) { try await first.value }
        guard case .attestation(let keyID, _)? = try await second.value else {
            Issue.record("The proof after the reset isn't an attestation")
            return
        }
        try await attestation.serverKnowsKey()
        let relaunched = try await proof(from: makeAttestation())
        #expect(relaunched == .assertion(keyID: keyID, data: Data("assertion-1".utf8)))
        #expect(keysMade == 2)
    }

    @Test func aResetIsKeptForTheNextLaunch() async throws {
        let attestation = makeAttestation()
        _ = try await proof(from: attestation)
        try await attestation.serverKnowsKey()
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
        try await attestation.serverKnowsKey()

        secrets.fail([.load], with: CoreError.deviceLocked)
        await #expect(throws: CoreError.deviceLocked) { try await proof(from: attestation) }
        #expect(keysMade == 1)

        secrets.stopFailing()
        let proof = try await proof(from: attestation)
        #expect(proof == .assertion(keyID: "key-1", data: Data("assertion-1".utf8)))
        #expect(keysMade == 1)
    }

    @Test(arguments: [
        (Data(), IdentityError.malformedStoredData),
        (Data([1, 0]), .malformedStoredData),
        (Data([1, 2]) + Data("key-9".utf8), .malformedStoredData),
        (Data([1, 0, 0xFF]), .malformedStoredData),
        (Data([2, 1]) + Data("key-9".utf8), .unsupportedVersion)
    ])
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
        try await attestation.serverKnowsKey()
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

/// An App Attest service that holds each key it's asked for until the test lets it go, and counts the checks of
/// whether the device can attest, over a scripted service that records the calls.
private final class HeldAppAttest: AppAttestService {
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
