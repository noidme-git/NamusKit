import CryptoKit
import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Logins that carry a proof of the install (App Attest), through `RelayCredential.attested`: each login carries the
/// install key's assertion over that login's client data (the relay, the challenge and the login key), and the key's
/// attestation in a second tag until the relay knows the key; each tag `[name, kind, key ID, object]`, the key ID and
/// object in unpadded base64url. The app learns each proof's key ID from `proofMade`, never from elsewhere. On a
/// scripted relay, with a fake signer and a fake App Attest service.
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

    /// A relay to log in to, with a credential for `alice` that `credential` makes over an attestation by `service`,
    /// handing its proofs to `made`: the kit's defaults unless a test gives its own.
    static func relay(
        url: URL = relayURL,
        service: FakeAppAttest,
        made: MadeProofs = MadeProofs(),
        credential: (InstallAttestation, MadeProofs) -> RelayCredential = { attestation, made in
            .attested(signer: FakeSigner(alice), attestation: attestation, proofMade: made.keep)
        }
    ) async -> (RelayHarness, InstallAttestation) {
        let harness = RelayHarness(url: url)
        let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
        await harness.relay.setCredentials([credential(attestation, made)])
        return (harness, attestation)
    }

    // MARK: The proof

    @Test func theFirstLoginCarriesAnAssertionOverItsOwnChallengeAndKeyBesideTheNewKeysAttestation() async throws {
        let service = FakeAppAttest(
            keyIDs: [installKeyID], attestations: [Data("attested".utf8)], assertions: [Data("asserted".utf8)]
        )
        let (harness, _) = await Self.relay(service: service)
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        let login = try await Self.nextLogin(on: socket)

        #expect(login.author == alice.publicKey)
        #expect(login.tags == [
            Event.Tag("relay", ["wss://relay.example.com"]),
            Event.Tag("challenge", ["challenge-1"]),
            Event.Tag("attest", ["assertion", installKeyIDInTags, "YXNzZXJ0ZWQ"]),
            Event.Tag("attest", ["attestation", installKeyIDInTags, "YXR0ZXN0ZWQ"])
        ])
        let loginKey = alice.publicKey.hexEncodedString()
        #expect(service.calls == [
            .generateKey,
            .attestKey(
                keyID: installKeyID,
                clientDataHash: Self.clientDataHash(
                    "nostr-attest-v1", "attestation", "wss://relay.example.com", installKeyIDInTags
                )
            ),
            .generateAssertion(
                keyID: installKeyID,
                clientDataHash: Self.clientDataHash(
                    "nostr-attest-v1", "assertion", "wss://relay.example.com", "challenge-1", loginKey
                )
            )
        ])
    }

    @Test func untilTheRelayKnowsTheKeyEachLoginsAssertionIsOverItsOwnChallengeBesideTheKeptAttestation() async throws {
        let service = FakeAppAttest(keyIDs: [installKeyID], attestations: [Data("attested".utf8)])
        let (harness, _) = await Self.relay(service: service)
        let socket = try await harness.open()
        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await Self.nextLogin(on: socket))

        socket.deliver(.challenge("challenge-2"))
        let login = try await Self.nextLogin(on: socket)

        #expect(login.tags.dropFirst(2) == [
            Event.Tag("attest", ["assertion", installKeyIDInTags, "YXNzZXJ0aW9uLTI"]),
            Event.Tag("attest", ["attestation", installKeyIDInTags, "YXR0ZXN0ZWQ"])
        ])
        #expect(service.calls.last == .generateAssertion(
            keyID: installKeyID,
            clientDataHash: Self.clientDataHash(
                "nostr-attest-v1", "assertion", "wss://relay.example.com", "challenge-2",
                alice.publicKey.hexEncodedString()
            )
        ))
    }

    @Test func theAppLearnsEachKeyIDFromProofMadeAndOnceTheRelayKnowsItLoginsCarryTheAssertionAlone() async throws {
        let service = FakeAppAttest(
            keyIDs: [installKeyID], attestations: [Data("attested".utf8)], assertions: [Data("asserted".utf8)]
        )
        let made = MadeProofs()
        let (harness, attestation) = await Self.relay(service: service, made: made)
        let socket = try await harness.open()
        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await Self.nextLogin(on: socket))
        // The relay accepted the login's attestation: the app passes on the key ID the credential handed it.
        try await attestation.serverKnowsKey(try made.latestKeyID())

        socket.deliver(.challenge("challenge-2"))
        let login = try await Self.nextLogin(on: socket)

        #expect(login.tags == [
            Event.Tag("relay", ["wss://relay.example.com"]),
            Event.Tag("challenge", ["challenge-2"]),
            Event.Tag("attest", ["assertion", installKeyIDInTags, "YXNzZXJ0aW9uLTI"])
        ])
        #expect(made.all == [
            InstallAttestation.Proof(
                keyID: installKeyID, assertion: Data("asserted".utf8), attestation: Data("attested".utf8)
            ),
            InstallAttestation.Proof(keyID: installKeyID, assertion: Data("assertion-2".utf8))
        ])
        #expect(service.calls.last == .generateAssertion(
            keyID: installKeyID,
            clientDataHash: Self.clientDataHash(
                "nostr-attest-v1", "assertion", "wss://relay.example.com", "challenge-2",
                alice.publicKey.hexEncodedString()
            )
        ))
    }

    @Test func theTagsNameAndTheLabelAreTheAppsAndTheRelayIsTheOneThatChallenged() async throws {
        let service = FakeAppAttest(
            keyIDs: [installKeyID], attestations: [Data("attested".utf8)], assertions: [Data("asserted".utf8)]
        )
        let (harness, _) = await Self.relay(url: otherRelayURL, service: service) { attestation, made in
            .attested(
                signer: FakeSigner(alice),
                attestation: attestation,
                tagName: "proof",
                label: "example-attest-v1",
                proofMade: made.keep
            )
        }
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        let login = try await Self.nextLogin(on: socket)

        #expect(login.tags.dropFirst(2) == [
            Event.Tag("proof", ["assertion", installKeyIDInTags, "YXNzZXJ0ZWQ"]),
            Event.Tag("proof", ["attestation", installKeyIDInTags, "YXR0ZXN0ZWQ"])
        ])
        #expect(service.calls.suffix(2) == [
            .attestKey(
                keyID: installKeyID,
                clientDataHash: Self.clientDataHash(
                    "example-attest-v1", "attestation", "wss://relay.example.org", installKeyIDInTags
                )
            ),
            .generateAssertion(
                keyID: installKeyID,
                clientDataHash: Self.clientDataHash(
                    "example-attest-v1", "assertion", "wss://relay.example.org", "challenge-1",
                    alice.publicKey.hexEncodedString()
                )
            )
        ])
    }

    // MARK: Without a proof

    @Test func aDeviceThatCantAttestLogsInWithoutTheTagAndHandsTheAppNoProof() async throws {
        let service = FakeAppAttest(isSupported: false)
        let made = MadeProofs()
        let (harness, _) = await Self.relay(service: service, made: made)
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))

        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })
        #expect(service.calls.isEmpty)
        #expect(made.all.isEmpty)
    }

    @Test func aProofThatFailsLeavesTheLoginWithoutTheTagForTheRelayToDecide() async throws {
        let service = FakeAppAttest(keyIDs: [installKeyID])
        service.fail(.attestKey, with: .serverUnavailable)
        let made = MadeProofs()
        let (harness, _) = await Self.relay(service: service, made: made)
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))

        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })
        #expect(made.all.isEmpty)
    }
}
