import CryptoKit
import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Logins that carry a proof of the install (App Attest), through `RelayCredential.attested`: an attestation of a new
/// key, then assertions over each challenge once the relay knows it, each in one tag, `[name, kind, key ID, base64]`,
/// over client data for that relay, challenge and login key. On a scripted relay, with a fake signer and a fake App
/// Attest service.
@Suite(.timeLimit(.minutes(1)))
struct AttestedLoginTests {
    /// What App Attest signs over: the SHA-256 of the client data, its fields one a line, as the relay builds it.
    static func clientDataHash(_ lines: String...) -> Data {
        Data(SHA256.hash(data: Data(lines.joined(separator: "\n").utf8)))
    }

    /// The login the relay's next message is, whatever tags it carries.
    static func nextLogin(on socket: ScriptedSocket) async throws -> Event {
        let message = try await socket.nextClientMessage()
        guard case .challengeResponse(let login) = message else {
            Issue.record("Expected a login, got \(message)")
            throw CancellationError()
        }
        return login
    }

    /// A relay to log in to, with a credential for `alice` that `credential` makes over an attestation by `service`:
    /// the kit's defaults unless a test gives its own.
    static func relay(
        url: URL = relayURL,
        service: FakeAppAttest,
        credential: (InstallAttestation) -> RelayCredential = { .attested(signer: FakeSigner(alice), attestation: $0) }
    ) async -> (RelayHarness, InstallAttestation) {
        let harness = RelayHarness(url: url)
        let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
        await harness.relay.setCredentials([credential(attestation)])
        return (harness, attestation)
    }

    // MARK: The proof

    @Test func theFirstLoginCarriesTheAttestationOfANewKeyForThatRelay() async throws {
        let service = FakeAppAttest(keyIDs: ["install-key"], attestations: [Data("attested".utf8)])
        let (harness, _) = await Self.relay(service: service)
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        let login = try await Self.nextLogin(on: socket)

        #expect(login.author == alice.publicKey)
        #expect(login.tags == [
            Event.Tag("relay", ["wss://relay.example.com"]),
            Event.Tag("challenge", ["challenge-1"]),
            Event.Tag("attest", ["attestation", "install-key", "YXR0ZXN0ZWQ="])
        ])
        #expect(service.calls == [
            .generateKey,
            .attestKey(
                keyID: "install-key",
                clientDataHash: Self.clientDataHash(
                    "nostr-attest-v1", "attestation", "wss://relay.example.com", "install-key"
                )
            )
        ])
    }

    @Test func onceTheRelayKnowsTheKeyEachLoginCarriesAnAssertionOverItsChallengeAndKey() async throws {
        let service = FakeAppAttest(keyIDs: ["install-key"], assertions: [Data("asserted".utf8)])
        let (harness, attestation) = await Self.relay(service: service)
        let socket = try await harness.open()
        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await Self.nextLogin(on: socket))
        try await attestation.serverKnowsKey("install-key")

        socket.deliver(.challenge("challenge-2"))
        let login = try await Self.nextLogin(on: socket)

        #expect(login.tags == [
            Event.Tag("relay", ["wss://relay.example.com"]),
            Event.Tag("challenge", ["challenge-2"]),
            Event.Tag("attest", ["assertion", "install-key", "YXNzZXJ0ZWQ="])
        ])
        let loginKey = alice.publicKey.hexEncodedString()
        #expect(service.calls.last == .generateAssertion(
            keyID: "install-key",
            clientDataHash: Self.clientDataHash(
                "nostr-attest-v1", "assertion", "wss://relay.example.com", "challenge-2", loginKey
            )
        ))
    }

    @Test func theTagsNameAndTheLabelAreTheAppsAndTheRelayIsTheOneThatChallenged() async throws {
        let service = FakeAppAttest(keyIDs: ["install-key"], attestations: [Data("attested".utf8)])
        let (harness, _) = await Self.relay(url: otherRelayURL, service: service) { attestation in
            .attested(signer: FakeSigner(alice), attestation: attestation, tagName: "proof", label: "example-attest-v1")
        }
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        let login = try await Self.nextLogin(on: socket)

        #expect(login.tags.last == Event.Tag("proof", ["attestation", "install-key", "YXR0ZXN0ZWQ="]))
        #expect(service.calls.last == .attestKey(
            keyID: "install-key",
            clientDataHash: Self.clientDataHash(
                "example-attest-v1", "attestation", "wss://relay.example.org", "install-key"
            )
        ))
    }

    // MARK: Without a proof

    @Test func aDeviceThatCantAttestLogsInWithoutTheTag() async throws {
        let service = FakeAppAttest(isSupported: false)
        let (harness, _) = await Self.relay(service: service)
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))

        await waitUntil { await harness.relay.acceptedKeys == [alice.publicKey] }
        #expect(service.calls.isEmpty)
    }

    @Test func aProofThatFailsLeavesTheLoginWithoutTheTagForTheRelayToDecide() async throws {
        let service = FakeAppAttest(keyIDs: ["install-key"])
        service.fail(.attestKey, with: .serverUnavailable)
        let (harness, _) = await Self.relay(service: service)
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))

        await waitUntil { await harness.relay.acceptedKeys == [alice.publicKey] }
    }
}
