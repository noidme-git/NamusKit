import CryptoKit
import Foundation
import NamusKitCoreTesting
import NamusKitIdentity
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// The relay vectors' `push-envelope` area: requests sealed by the kit's own code in a push relay's format, for a
/// relay's tests to open with the case's server key, and an answer to each, for the relay to seal back byte for byte
/// and the kit to open.
///
/// HPKE makes a fresh encapsulated key for every request, so the cases seal to a recipient whose ephemeral key is
/// pinned, and seal each answer under the case's nonce: the bytes come out the same on every run. Each case's server
/// key, nonce and request ID are its own; every key, label and word is the tests', and no relay uses them.
///
/// A relay reads each case as: open `expect.envelope` with `input.serverPrivateKey` under `input.serverKeyID` and the
/// labels, which gives `input.request` and `expect.answerKey`; seal `input.answer` with that key, `input.answerNonce`
/// and `input.requestID` as the associated data, which gives `expect.sealedAnswer`. Bytes are lowercase hex; the JSON
/// is text.
struct PushEnvelopeVectorTests {
    /// One case: the key its request is sealed to, the labels, the request's ID and JSON, and the answer's JSON.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let keyID: UInt8
        let labels: PushRelayConfiguration.Labels
        let requestID: Data
        /// The request's JSON, as text.
        let request: String
        /// The answer's JSON, as text.
        let answer: String

        var testDescription: String { name }

        init(
            _ name: String,
            keyID: UInt8 = 1,
            labels: PushRelayConfiguration.Labels = .example,
            requestID: String,
            request: String,
            answer: String
        ) {
            self.name = name
            self.keyID = keyID
            self.labels = labels
            // swiftlint:disable:next force_try
            self.requestID = try! Hex.decode(requestID)
            self.request = request
            self.answer = answer
        }

        /// The request's JSON in UTF-8.
        var requestJSON: Data {
            Data(request.utf8)
        }

        /// The answer's JSON in UTF-8.
        var answerJSON: Data {
            Data(answer.utf8)
        }

        /// The case's own bytes for `use`, the same on every run: the start of SHA-256 over its name and the use.
        func bytes(_ use: String, count: Int) -> Data {
            Data(SHA256.hash(data: Data("push-envelope/\(name)/\(use)".utf8)).prefix(count))
        }

        /// The case's server key, which no relay holds.
        func serverKey() throws -> PrivateAgreementKey {
            try PrivateAgreementKey(rawRepresentation: bytes("server-key", count: 32))
        }

        /// The nonce the case's answer is sealed under.
        var answerNonce: Data {
            bytes("answer-nonce", count: 12)
        }
    }

    /// The cases: each request's JSON as the client writes it, with its ID as `"id"`, and each answer's as a relay's.
    static let samples = [
        Sample(
            "hello",
            requestID: "000102030405060708090a0b0c0d0e0f",
            request: #"{"id":"AAECAwQFBgcICQoLDA0ODw","op":"hello","ts":1767225600}"#,
            answer: #"{"result":"ok","ts":1767225600}"#
        ),
        Sample(
            "second-key",
            keyID: 2,
            requestID: "101112131415161718191a1b1c1d1e1f",
            request: #"{"id":"EBESExQVFhcYGRobHB0eHw","op":"hello","ts":1767225600}"#,
            answer: #"{"result":"ok","ts":1767225600}"#
        ),
        Sample(
            "highest-key-id",
            keyID: 255,
            requestID: "202122232425262728292a2b2c2d2e2f",
            request: #"{"id":"ICEiIyQlJicoKSorLC0uLw","op":"hello","ts":1767225600}"#,
            answer: #"{"result":"ok","ts":1767225600}"#
        ),
        Sample(
            "longest-request-and-answer",
            requestID: "303132333435363738393a3b3c3d3e3f",
            request: #"{"fill":""# + String(repeating: "a", count: 6_023)
                + #"","id":"MDEyMzQ1Njc4OTo7PD0-Pw","op":"push","ts":1767225600}"#,
            answer: #"{"fill":""# + String(repeating: "a", count: 185) + #"","result":"ok","ts":1767225600}"#
        ),
        Sample(
            "utf-8-text",
            requestID: "404142434445464748494a4b4c4d4e4f",
            request: #"{"id":"QEFCQ0RFRkdISUpLTE1OTw","op":"note","text":"चाय ☕ café","ts":1767225600}"#,
            answer: #"{"result":"ok","text":"नमस्ते"}"#
        ),
        Sample(
            "other-labels",
            labels: PushRelayConfiguration.Labels(
                request: Data("example-push/v2/req".utf8),
                answer: Data("example-push/v2/resp".utf8),
                pass: Data("example-push/v2/pass".utf8),
                lines: Data("example-push/v2/set".utf8)
            ),
            requestID: "505152535455565758595a5b5c5d5e5f",
            request: #"{"id":"UFFSU1RVVldYWVpbXF1eXw","op":"hello","ts":1767225600}"#,
            answer: #"{"result":"ok","ts":1767225600}"#
        )
    ]

    /// What the kit and a relay make of one case: the request the kit sealed, as the relay opened it, and the answer
    /// the relay sealed under the case's nonce.
    struct Made {
        let request: PushEnvelope.SealedRequest
        let opened: TestPushServer.Opened
        let sealedAnswer: Data
    }

    /// Seals `sample`'s request with the kit's own code, to the case's key with the pinned ephemeral key; opens it as
    /// a relay does; and seals the case's answer back under the key the relay's side exported.
    func made(_ sample: Sample) throws -> Made {
        let serverKey = try sample.serverKey()
        let recipient = try PinnedEphemeralRecipient(serverKey.publicKey)
        let request = try PushEnvelope(labels: sample.labels)
            .seal(sample.requestJSON, requestID: sample.requestID, keyID: sample.keyID, to: recipient)
        let opened = try TestPushServer(keys: [sample.keyID: serverKey], labels: sample.labels).open(request.body)
        let sealedAnswer = TestPushServer.sealAnswer(
            sample.answerJSON,
            requestID: sample.requestID,
            answerKey: opened.answerKey,
            nonce: try AES.GCM.Nonce(data: sample.answerNonce)
        )
        return Made(request: request, opened: opened, sealedAnswer: sealedAnswer)
    }

    // MARK: The cases

    @Test(arguments: samples)
    func eachCaseOpensAsTheFormatSays(_ sample: Sample) throws {
        let made = try made(sample)

        #expect(made.request.body.count == 6_144)
        #expect(made.request.body.prefix(2) == Data([1, sample.keyID]))
        #expect(made.opened.json == sample.requestJSON)
        #expect(made.opened.answerKey.bytes == made.request.answerKey.bytes)
        #expect(made.sealedAnswer.count == 256)
        #expect(made.sealedAnswer.prefix(12) == sample.answerNonce)
        #expect(made.request.openAnswer(made.sealedAnswer) == sample.answerJSON)
    }

    @Test func eachRequestIDIsTheOneItsJSONCarries() throws {
        for sample in Self.samples {
            guard case .object(let fields) = try JSONValue(parsing: sample.requestJSON),
                  case .string(let id)? = fields["id"] else {
                Issue.record("\(sample.name)'s request has no \"id\"")
                continue
            }
            #expect(try Base64URL.decode(id) == sample.requestID, "\(sample.name)")
        }
    }

    @Test func theLongestCaseFillsTheFormat() throws {
        let longest = try #require(Self.samples.first { $0.name == "longest-request-and-answer" })

        #expect(longest.requestJSON.count == 6_092)
        #expect(longest.answerJSON.count == 226)
    }

    @Test func thePinnedEphemeralKeyMakesTheSameRequestEachTime() throws {
        let sample = Self.samples[0]
        let first = try made(sample).request.body
        let second = try made(sample).request.body

        #expect(first == second)
        #expect(first[2..<34] == PinnedEphemeralKey().publicKey.key.rawRepresentation)
    }

    @Test func eachCaseHasAServerKeyOfItsOwn() throws {
        let keys = try Self.samples.map { try $0.serverKey().rawRepresentation }

        #expect(Set(keys).count == Self.samples.count)
    }

    // MARK: The area

    @Test func thePushEnvelopeAreaIsWhatTheKitMakes() throws {
        let cases = try Self.samples.map { sample in
            let made = try made(sample)
            return RelayVectors.Case(
                sample.name,
                input: Input(sample: sample, serverKey: try sample.serverKey()),
                expect: Expect(made: made)
            )
        }
        try RelayVectors.check(area: "push-envelope", cases)
    }

    /// What a case starts from: the relay's key and labels, the pinned ephemeral key, the request's ID and JSON, and
    /// the answer's JSON and nonce.
    struct Input: Encodable, Sendable {
        let answer: String
        let answerLabel: String
        let answerNonce: String
        let ephemeralPrivateKey: String
        let request: String
        let requestID: String
        let requestLabel: String
        let serverKeyID: UInt8
        let serverPrivateKey: String

        init(sample: Sample, serverKey: PrivateAgreementKey) {
            answer = sample.answer
            answerLabel = Hex.encode(sample.labels.answer)
            answerNonce = Hex.encode(sample.answerNonce)
            ephemeralPrivateKey = Hex.encode(PinnedEphemeralKey.rawRepresentation)
            request = sample.request
            requestID = Hex.encode(sample.requestID)
            requestLabel = Hex.encode(sample.labels.request)
            serverKeyID = sample.keyID
            serverPrivateKey = Hex.encode(serverKey.rawRepresentation)
        }
    }

    /// What the format makes of a case: the request's envelope, the key its answer is sealed with, and the answer.
    struct Expect: Encodable, Sendable {
        let answerKey: String
        let envelope: String
        let sealedAnswer: String

        init(made: Made) {
            answerKey = Hex.encode(made.request.answerKey.bytes)
            envelope = Hex.encode(made.request.body)
            sealedAnswer = Hex.encode(made.sealedAnswer)
        }
    }
}

/// An X25519 recipient whose ephemeral key, which CryptoKit's HPKE makes from the recipient key's type, is always
/// ``PinnedEphemeralKey``: sealing to it makes the same encapsulated key, and so the same bytes, every time. Only the
/// vectors seal to it; a real request's encapsulated key is fresh.
private struct PinnedEphemeralRecipient: HPKEDiffieHellmanPublicKey {
    typealias EphemeralPrivateKey = PinnedEphemeralKey

    let key: Curve25519.KeyAgreement.PublicKey

    init(_ key: Curve25519.KeyAgreement.PublicKey) {
        self.key = key
    }

    init(_ key: PublicAgreementKey) throws {
        self.key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: key.rawRepresentation)
    }

    init<Bytes: ContiguousBytes>(_ serialization: Bytes, kem: HPKE.KEM) throws {
        key = try Curve25519.KeyAgreement.PublicKey(serialization, kem: kem)
    }

    func hpkeRepresentation(kem: HPKE.KEM) throws -> Data {
        try key.hpkeRepresentation(kem: kem)
    }
}

/// The one ephemeral key the vectors' requests are sealed with: its private half is in every case, so anyone can make
/// the envelopes again.
private struct PinnedEphemeralKey: HPKEDiffieHellmanPrivateKeyGeneration {
    static let rawRepresentation = Data(SHA256.hash(data: Data("push-envelope/ephemeral-key".utf8)))

    let key: Curve25519.KeyAgreement.PrivateKey

    init() {
        // swiftlint:disable:next force_try
        key = try! Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Self.rawRepresentation)
    }

    var publicKey: PinnedEphemeralRecipient {
        PinnedEphemeralRecipient(key.publicKey)
    }

    func sharedSecretFromKeyAgreement(with publicKeyShare: PinnedEphemeralRecipient) throws -> SharedSecret {
        try key.sharedSecretFromKeyAgreement(with: publicKeyShare.key)
    }
}

extension SymmetricKey {
    /// The key's bytes, to compare and write down.
    fileprivate var bytes: Data {
        withUnsafeBytes { Data($0) }
    }
}
