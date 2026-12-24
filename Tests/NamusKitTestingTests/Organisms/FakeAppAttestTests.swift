import Foundation
import NamusKitIdentity
import NamusKitTesting
import Testing

/// The scripted App Attest service: the key IDs and proofs a test gives it, then numbered ones, whether the device
/// can attest, and every call it receives with its client-data hash. Each test calls it as an `AppAttestService`, the
/// way the code under test does.
@Suite(.timeLimit(.minutes(1))) struct FakeAppAttestTests {
    @Test func keyIDsComeAsScriptedThenNumbered() async throws {
        let service: any AppAttestService = FakeAppAttest(keyIDs: ["first", "second"])

        let keyIDs = [
            try await service.generateKey(),
            try await service.generateKey(),
            try await service.generateKey()
        ]

        #expect(keyIDs == ["first", "second", "key-3"])
    }

    @Test func attestationsComeAsScriptedThenNumbered() async throws {
        let service: any AppAttestService = FakeAppAttest(attestations: [Data("scripted".utf8)])

        let first = try await service.attestKey("key-1", clientDataHash: Data([1]))
        let second = try await service.attestKey("key-1", clientDataHash: Data([2]))

        #expect(first == Data("scripted".utf8))
        #expect(second == Data("attestation-2".utf8))
    }

    @Test func assertionsComeAsScriptedThenNumbered() async throws {
        let service: any AppAttestService = FakeAppAttest(assertions: [Data("scripted".utf8)])

        let first = try await service.generateAssertion("key-1", clientDataHash: Data([1]))
        let second = try await service.generateAssertion("key-1", clientDataHash: Data([2]))

        #expect(first == Data("scripted".utf8))
        #expect(second == Data("assertion-2".utf8))
    }

    @Test func everyCallIsRecordedWithItsKeyIDAndClientDataHash() async throws {
        let fake = FakeAppAttest()
        let service: any AppAttestService = fake

        let keyID = try await service.generateKey()
        _ = try await service.attestKey(keyID, clientDataHash: Data([0xA1]))
        _ = try await service.generateAssertion(keyID, clientDataHash: Data([0xB2]))

        #expect(fake.calls == [
            .generateKey,
            .attestKey(keyID: "key-1", clientDataHash: Data([0xA1])),
            .generateAssertion(keyID: "key-1", clientDataHash: Data([0xB2]))
        ])
    }

    @Test func scriptedFailuresComeOneACallInOrderThenItAnswersAgain() async throws {
        let fake = FakeAppAttest()
        let service: any AppAttestService = fake
        fake.fail(.attestKey, with: .serverUnavailable, .invalidKey)

        await #expect(throws: AppAttestError.serverUnavailable) {
            try await service.attestKey("key-1", clientDataHash: Data([1]))
        }
        await #expect(throws: AppAttestError.invalidKey) {
            try await service.attestKey("key-1", clientDataHash: Data([2]))
        }
        let attested = try await service.attestKey("key-1", clientDataHash: Data([3]))

        #expect(attested == Data("attestation-1".utf8))
        #expect(fake.calls == [
            .attestKey(keyID: "key-1", clientDataHash: Data([1])),
            .attestKey(keyID: "key-1", clientDataHash: Data([2])),
            .attestKey(keyID: "key-1", clientDataHash: Data([3]))
        ])
    }

    @Test func aScriptedFailureIsOnlyForTheCallsItNames() async throws {
        let fake = FakeAppAttest(keyIDs: ["first"])
        let service: any AppAttestService = fake
        fake.fail(.generateAssertion, with: .invalidKey)
        fake.fail(.generateKey, with: .failed(code: 0))

        await #expect(throws: AppAttestError.failed(code: 0)) { try await service.generateKey() }
        let keyID = try await service.generateKey()
        let attested = try await service.attestKey(keyID, clientDataHash: Data([1]))
        await #expect(throws: AppAttestError.invalidKey) {
            try await service.generateAssertion(keyID, clientDataHash: Data([2]))
        }
        let asserted = try await service.generateAssertion(keyID, clientDataHash: Data([3]))

        #expect(keyID == "first")
        #expect(attested == Data("attestation-1".utf8))
        #expect(asserted == Data("assertion-1".utf8))
    }

    @Test func whetherTheDeviceCanAttestIsTheTestsToSet() {
        let fake = FakeAppAttest(isSupported: false)
        #expect(fake.isSupported == false)
        #expect(FakeAppAttest().isSupported)

        fake.isSupported = true

        let service: any AppAttestService = fake
        #expect(service.isSupported)
        #expect(fake.calls.isEmpty)
    }
}
