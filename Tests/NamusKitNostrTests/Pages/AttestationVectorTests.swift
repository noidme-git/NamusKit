import CryptoKit
import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// The relay vectors' `attest-client-data` area: what an attested login (`RelayCredential.attested`) proves, so a
/// relay's tests can check they build the same client data the device signed over, and read the tags as the kit
/// writes them.
///
/// Each sample is one login: what the relay knows (the label, its own URL as the login's `relay` tag holds it, the
/// challenge and the login's key), the key ID App Attest gave, and the objects it made: an assertion, and an
/// attestation while the relay doesn't know the key. The area's file holds the client data of each object, its
/// SHA-256, which App Attest signs over, and the login's proof tags, the key ID and objects in unpadded base64url. The
/// labels and hosts are neutral; the objects are made-up bytes, as a fake device gives them, since a relay checks a
/// real one with Apple's certificates and the key it keeps, which no vector can stand in for.
@Suite(.timeLimit(.minutes(1)))
struct AttestationVectorTests {
    /// The key every login is by: a test key, which protects nothing.
    static let loginKey = PrivateKey(testSeed: "attested-login")

    /// One login's proof: what the relay knows, what App Attest gave, and what the kit should make of them, worked out
    /// by hand.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let label: String
        let tagName: String
        let relay: URL
        let challenge: String
        /// The key ID as App Attest gave it: standard base64.
        let keyID: String
        /// The assertion App Attest made, in hex.
        let assertion: String
        /// The attestation App Attest made, in hex, while the relay doesn't know the key; nil once it does.
        let attestation: String?
        /// The assertion's client data, its fields one a line, as the relay builds it.
        let assertionClientData: String
        /// The attestation's client data, while there's an attestation.
        let attestationClientData: String?
        /// The login's proof tags, after NIP-42's own.
        let tags: [[String]]

        var testDescription: String { name }
    }

    static let firstKeyID = installKeyID
    static let firstKeyIDInTags = installKeyIDInTags
    static let secondKeyID = "N40u0Z8bXDEJGzbDp+v36Er/bDQta/vaM0ChqIf1LAI="
    static let secondKeyIDInTags = "N40u0Z8bXDEJGzbDp-v36Er_bDQta_vaM0ChqIf1LAI"
    static let loginKeyHex = loginKey.publicKey.hexEncodedString()

    static let samples = [
        Sample(
            name: "a-first-login-with-the-attestation-beside-the-assertion",
            label: "nostr-attest-v1",
            tagName: "attest",
            relay: URL(string: "wss://relay.example.com")!,
            challenge: "challenge-1",
            keyID: firstKeyID,
            assertion: "a169617373657274696f6e",
            attestation: "a1636d7367686174746573746564",
            assertionClientData: "nostr-attest-v1\nassertion\nwss://relay.example.com\nchallenge-1\n" + loginKeyHex,
            attestationClientData: "nostr-attest-v1\nattestation\nwss://relay.example.com\n" + firstKeyIDInTags,
            tags: [
                ["attest", "assertion", firstKeyIDInTags, "oWlhc3NlcnRpb24"],
                ["attest", "attestation", firstKeyIDInTags, "oWNtc2doYXR0ZXN0ZWQ"]
            ]
        ),
        Sample(
            name: "a-login-once-the-relay-knows-the-key",
            label: "nostr-attest-v1",
            tagName: "attest",
            relay: URL(string: "wss://relay.example.com")!,
            challenge: "challenge-2",
            keyID: firstKeyID,
            assertion: "a169617373657274696f6e",
            attestation: nil,
            assertionClientData: "nostr-attest-v1\nassertion\nwss://relay.example.com\nchallenge-2\n" + loginKeyHex,
            attestationClientData: nil,
            tags: [["attest", "assertion", firstKeyIDInTags, "oWlhc3NlcnRpb24"]]
        ),
        Sample(
            name: "an-apps-own-label-and-tag-name",
            label: "example-attest-v2",
            tagName: "proof",
            relay: URL(string: "wss://relay.example.org")!,
            challenge: "6f0a2b7c-4d1e-4b8a-9c3f-2e5d7a1b0c9e",
            keyID: secondKeyID,
            assertion: "00ff10",
            attestation: "fbff",
            assertionClientData: "example-attest-v2\nassertion\nwss://relay.example.org\n"
                + "6f0a2b7c-4d1e-4b8a-9c3f-2e5d7a1b0c9e\n" + loginKeyHex,
            attestationClientData: "example-attest-v2\nattestation\nwss://relay.example.org\n" + secondKeyIDInTags,
            tags: [
                ["proof", "assertion", secondKeyIDInTags, "AP8Q"],
                ["proof", "attestation", secondKeyIDInTags, "-_8"]
            ]
        ),
        Sample(
            name: "relay-url-as-the-login-names-it-with-its-port-path-and-slash",
            label: "nostr-attest-v1",
            tagName: "attest",
            relay: URL(string: "wss://relay.example.net:7447/inbox/")!,
            challenge: "challenge-1",
            keyID: secondKeyID,
            assertion: "00ff10",
            attestation: "deadbeef",
            assertionClientData: "nostr-attest-v1\nassertion\nwss://relay.example.net:7447/inbox/\nchallenge-1\n"
                + loginKeyHex,
            attestationClientData: "nostr-attest-v1\nattestation\nwss://relay.example.net:7447/inbox/\n"
                + secondKeyIDInTags,
            tags: [
                ["attest", "assertion", secondKeyIDInTags, "AP8Q"],
                ["attest", "attestation", secondKeyIDInTags, "3q2-7w"]
            ]
        )
    ]

    /// A case's input: what the relay knows, and what App Attest gave.
    struct Input: Encodable, Sendable {
        /// The assertion App Attest made, in hex.
        let assertion: String
        /// The attestation App Attest made, in hex; only while the relay doesn't know the key.
        let attestation: String?
        let challenge: String
        /// The key ID as App Attest gave it, in standard base64.
        let keyID: String
        let label: String
        /// The login's public key, in hex.
        let loginKey: String
        let relay: String
        let tagName: String

        init(_ sample: Sample) {
            assertion = sample.assertion
            attestation = sample.attestation
            challenge = sample.challenge
            keyID = sample.keyID
            label = sample.label
            loginKey = AttestationVectorTests.loginKeyHex
            relay = sample.relay.absoluteString
            tagName = sample.tagName
        }
    }

    /// What the kit makes of it: each object's client data and the hash App Attest was asked to sign over, and the
    /// login's proof tags.
    struct Expect: Encodable, Sendable {
        let assertionClientData: String
        /// The SHA-256 of `assertionClientData`, in hex.
        let assertionClientDataHash: String
        /// Only while there's an attestation.
        let attestationClientData: String?
        /// The SHA-256 of `attestationClientData`, in hex.
        let attestationClientDataHash: String?
        let tags: [[String]]
    }

    /// What the kit makes for `sample`: an attested credential's tags for a login to the sample's relay, with the
    /// hashes the device was asked to sign over and the client data the kit built for them. A login once the relay
    /// knows the key comes after a first login, whose key ID the credential handed over, as an app passes it on.
    static func made(for sample: Sample) async throws -> Expect {
        let assertion = try Hex.decode(sample.assertion)
        let attestationObject = try Hex.decode(sample.attestation ?? "a0")
        let service = FakeAppAttest(
            keyIDs: [sample.keyID],
            attestations: [attestationObject],
            assertions: sample.attestation == nil ? [Data([0]), assertion] : [assertion]
        )
        let attestation = InstallAttestation(service: service, secrets: InMemorySecretStore())
        let made = MadeProofs()
        let credential = RelayCredential.attested(
            signer: FakeSigner(loginKey),
            attestation: attestation,
            tagName: sample.tagName,
            label: sample.label,
            proofMade: made.keep
        )
        let tags = try #require(credential.loginTags)
        if sample.attestation == nil {
            _ = try await tags(
                LoginContext(relay: sample.relay, challenge: "challenge-0", publicKey: loginKey.publicKey)
            )
            try await attestation.serverKnowsKey(try made.latestKeyID())
        }
        let login = try await tags(
            LoginContext(relay: sample.relay, challenge: sample.challenge, publicKey: loginKey.publicKey)
        )

        let server = sample.relay.absoluteString
        let assertionData = AttestationClientData.assertion(
            label: sample.label, server: server, challenge: sample.challenge, loginKey: loginKeyHex
        )
        let attestationData = AttestationClientData.attestation(
            label: sample.label, server: server, keyID: try #require(login.first?.values.dropFirst().first)
        )
        let asserted: Data? = switch service.calls.last {
        case let .generateAssertion(_, hash): hash
        default: nil
        }
        let attested: Data? = service.calls.lazy.compactMap { call -> Data? in
            guard case let .attestKey(_, hash) = call else { return nil }
            return hash
        }.first
        let hasAttestation = login.count == 2
        return Expect(
            assertionClientData: try #require(String(bytes: assertionData.bytes, encoding: .utf8)),
            assertionClientDataHash: Hex.encode(try #require(asserted)),
            attestationClientData: hasAttestation ? String(bytes: attestationData.bytes, encoding: .utf8) : nil,
            attestationClientDataHash: hasAttestation ? attested.map { Hex.encode($0) } : nil,
            tags: login.map(\.fields)
        )
    }

    @Test(arguments: samples)
    func eachLoginsProofsAreOverTheClientDataTheRelayBuildsAndGoInItsTags(_ sample: Sample) async throws {
        let made = try await Self.made(for: sample)

        #expect(made.assertionClientData == sample.assertionClientData)
        #expect(made.assertionClientDataHash == Self.sha256(sample.assertionClientData))
        #expect(made.attestationClientData == sample.attestationClientData)
        #expect(made.attestationClientDataHash == sample.attestationClientData.map(Self.sha256))
        #expect(made.tags == sample.tags)
    }

    @Test func theAttestClientDataAreaIsWhatTheKitMakes() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            cases.append(RelayVectors.Case(sample.name, input: Input(sample), expect: try await Self.made(for: sample)))
        }
        try RelayVectors.check(area: "attest-client-data", cases)
    }

    /// The SHA-256 of `text`'s UTF-8, in hex.
    static func sha256(_ text: String) -> String {
        Hex.encode(Data(SHA256.hash(data: Data(text.utf8))))
    }
}
