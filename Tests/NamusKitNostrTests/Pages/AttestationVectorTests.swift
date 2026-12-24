import CryptoKit
import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// The relay vectors' `attest-client-data` area: what an attested login (`RelayCredential.attested`) proves, so a
/// relay's tests can check they build the same client data the device signed over, and read the tag as the kit
/// writes it.
///
/// For each kind of proof, each sample gives what the relay knows (the label, its own URL as the login's `relay` tag
/// holds it, the key ID, and for an assertion the challenge and the login's key) and the object App Attest gave. The
/// area's file holds the client data, its SHA-256, which App Attest signs over, and the login's tag. The labels and
/// hosts are neutral; the App Attest objects are made-up bytes, as a fake device gives them, since a relay checks a
/// real one with Apple's certificates and the key it keeps, which no vector can stand in for.
@Suite(.timeLimit(.minutes(1)))
struct AttestationVectorTests {
    /// The key every assertion's login is by: a test key, which protects nothing.
    static let loginKey = PrivateKey(testSeed: "attested-login")

    /// One proof: what the relay knows, what App Attest gave, and the client data worked out by hand.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        /// `attestation` or `assertion`.
        let kind: String
        let label: String
        let tagName: String
        let relay: URL
        let keyID: String
        /// The challenge an assertion answers; nil for an attestation.
        let challenge: String?
        /// The object App Attest gave, in hex.
        let object: String
        /// The client data, its fields one a line, as the relay builds it.
        let clientData: String

        var testDescription: String { name }
    }

    static let samples = [
        Sample(
            name: "attestation",
            kind: "attestation",
            label: "nostr-attest-v1",
            tagName: "attest",
            relay: URL(string: "wss://relay.example.com")!,
            keyID: "aW5zdGFsbC1rZXktMQ==",
            challenge: nil,
            object: "a1636d7367686174746573746564",
            clientData: "nostr-attest-v1\nattestation\nwss://relay.example.com\naW5zdGFsbC1rZXktMQ=="
        ),
        Sample(
            name: "assertion",
            kind: "assertion",
            label: "nostr-attest-v1",
            tagName: "attest",
            relay: URL(string: "wss://relay.example.com")!,
            keyID: "aW5zdGFsbC1rZXktMQ==",
            challenge: "challenge-1",
            object: "a169617373657274696f6e",
            clientData: "nostr-attest-v1\nassertion\nwss://relay.example.com\nchallenge-1\n"
                + loginKey.publicKey.hexEncodedString()
        ),
        Sample(
            name: "assertion-with-an-apps-own-label-and-tag-name",
            kind: "assertion",
            label: "example-attest-v2",
            tagName: "proof",
            relay: URL(string: "wss://relay.example.org")!,
            keyID: "a2V5LTI=",
            challenge: "6f0a2b7c-4d1e-4b8a-9c3f-2e5d7a1b0c9e",
            object: "00ff10",
            clientData: "example-attest-v2\nassertion\nwss://relay.example.org\n"
                + "6f0a2b7c-4d1e-4b8a-9c3f-2e5d7a1b0c9e\n" + loginKey.publicKey.hexEncodedString()
        ),
        Sample(
            name: "relay-url-as-the-login-names-it-with-its-port-path-and-slash",
            kind: "attestation",
            label: "nostr-attest-v1",
            tagName: "attest",
            relay: URL(string: "wss://relay.example.net:7447/inbox/")!,
            keyID: "a2V5LTM=",
            challenge: nil,
            object: "deadbeef",
            clientData: "nostr-attest-v1\nattestation\nwss://relay.example.net:7447/inbox/\na2V5LTM="
        )
    ]

    /// A case's input: what the relay knows, and the object App Attest gave.
    struct Input: Encodable, Sendable {
        let challenge: String?
        let keyID: String
        let kind: String
        let label: String
        /// The login's public key, in hex; only for an assertion.
        let loginKey: String?
        /// The object App Attest gave, in hex.
        let object: String
        let relay: String
        let tagName: String

        init(_ sample: Sample) {
            challenge = sample.challenge
            keyID = sample.keyID
            kind = sample.kind
            label = sample.label
            loginKey = sample.challenge == nil ? nil : AttestationVectorTests.loginKey.publicKey.hexEncodedString()
            object = sample.object
            relay = sample.relay.absoluteString
            tagName = sample.tagName
        }
    }

    /// What the kit makes of it: the client data, the hash App Attest was asked to sign over, and the login's tag.
    struct Expect: Encodable, Sendable {
        let clientData: String
        /// The SHA-256 of `clientData`, in hex.
        let clientDataHash: String
        let tag: [String]
    }

    /// What the kit makes for `sample`: an attested credential's tag for a login to the sample's relay, with the hash
    /// the device was asked to sign over and the client data the kit built for it.
    static func made(for sample: Sample) async throws -> Expect {
        let object = try Hex.decode(sample.object)
        let service = FakeAppAttest(keyIDs: [sample.keyID], attestations: [object], assertions: [object])
        let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
        let credential = RelayCredential.attested(
            signer: FakeSigner(loginKey), attestation: attestation, tagName: sample.tagName, label: sample.label
        )
        let tags = try #require(credential.loginTags)
        let challenge = sample.challenge ?? "challenge-0"
        if sample.kind == "assertion" {
            // An assertion comes once the relay knows the key: attest it first, and say the relay accepted it.
            _ = try await tags(
                LoginContext(relay: sample.relay, challenge: "challenge-0", publicKey: loginKey.publicKey)
            )
            try await attestation.serverKnowsKey(sample.keyID)
        }
        let made = try await tags(
            LoginContext(relay: sample.relay, challenge: challenge, publicKey: loginKey.publicKey)
        )

        let server = sample.relay.absoluteString
        let clientData = sample.kind == "assertion"
            ? AttestationClientData.assertion(
                label: sample.label,
                server: server,
                challenge: challenge,
                loginKey: loginKey.publicKey.hexEncodedString()
            )
            : AttestationClientData.attestation(label: sample.label, server: server, keyID: sample.keyID)
        let signedOver: Data? = switch service.calls.last {
        case let .attestKey(_, hash), let .generateAssertion(_, hash): hash
        default: nil
        }
        return Expect(
            clientData: try #require(String(bytes: clientData.bytes, encoding: .utf8)),
            clientDataHash: Hex.encode(try #require(signedOver)),
            tag: try #require(made.first).fields
        )
    }

    @Test(arguments: samples)
    func eachProofIsOverTheClientDataTheRelayBuildsAndGoesInOneTag(_ sample: Sample) async throws {
        let made = try await Self.made(for: sample)

        #expect(made.clientData == sample.clientData)
        #expect(made.clientDataHash == Hex.encode(Data(SHA256.hash(data: Data(sample.clientData.utf8)))))
        #expect(made.tag == [
            sample.tagName, sample.kind, sample.keyID, try Hex.decode(sample.object).base64EncodedString()
        ])
    }

    @Test func theAttestClientDataAreaIsWhatTheKitMakes() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            cases.append(RelayVectors.Case(sample.name, input: Input(sample), expect: try await Self.made(for: sample)))
        }
        try RelayVectors.check(area: "attest-client-data", cases)
    }
}
