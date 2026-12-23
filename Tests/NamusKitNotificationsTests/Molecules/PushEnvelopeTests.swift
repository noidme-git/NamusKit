import CryptoKit
import Foundation
import Testing
@testable import NamusKitNotifications

/// The push relay's format, checked against a test server written from it: what the kit seals opens there, byte for
/// byte where the format fixes the bytes.
@Suite("Push envelope")
struct PushEnvelopeTests {
    let server = TestPushServer(keyIDs: [7])
    let envelope = PushEnvelope(labels: .example)
    let requestID = Data(0..<16)
    let json = Data(#"{"id":"AAECAwQFBgcICQoLDA0ODw","op":"hello","ts":1767225600}"#.utf8)

    func sealed(_ json: Data? = nil) throws -> PushEnvelope.SealedRequest {
        try envelope.seal(json ?? self.json, requestID: requestID, to: server.serverKey(7))
    }

    // MARK: Requests

    @Test func theTestServerOpensWhatTheKitSeals() throws {
        let opened = try server.open(sealed().body)

        #expect(opened.json == json)
        #expect(opened.keyID == 7)
    }

    @Test("A request is 6,144 bytes whatever its JSON's size", arguments: [0, 1, 300, 6_092])
    func aRequestIsAlwaysTheSameSize(jsonByteCount: Int) throws {
        let body = try sealed(Data(repeating: 0x20, count: jsonByteCount)).body

        #expect(body.count == 6_144)
        #expect(try server.open(body).json.count == jsonByteCount)
    }

    @Test func aRequestStartsWithTheVersionTheKeyIDAndTheEncapsulatedKey() throws {
        let body = [UInt8](try sealed().body)

        #expect(body[0] == 1)
        #expect(body[1] == 7)
        // The encapsulated key is an X25519 public key: 32 bytes the ciphertext follows.
        #expect((try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: body[2..<34])) != nil)
    }

    @Test func theFirstTwoBytesAreBoundToTheCiphertext() throws {
        var otherVersion = try sealed().body
        otherVersion[otherVersion.startIndex] = 2
        #expect(throws: TestPushServer.Refusal.authentication) {
            try server.open(otherVersion, acceptingAnyVersion: true)
        }

        // The same private key under another ID: only the key ID's byte differs.
        var otherID = try sealed().body
        otherID[otherID.startIndex + 1] = 8
        let sameKeyUnderID8 = TestPushServer(keys: [8: server.keys[7]!], labels: .example)
        #expect(throws: TestPushServer.Refusal.authentication) { try sameKeyUnderID8.open(otherID) }
    }

    @Test func thePlaintextIsTheLengthTheJSONThenZeros() throws {
        let plaintext = [UInt8](try server.open(sealed().body).plaintext)

        #expect(plaintext.count == 6_094)
        #expect(Int(plaintext[0]) << 8 | Int(plaintext[1]) == json.count)
        #expect(Data(plaintext[2..<(2 + json.count)]) == json)
        #expect(plaintext[(2 + json.count)...].allSatisfy { $0 == 0 })
    }

    @Test func jsonThatDoesntFitIsRefused() throws {
        #expect(throws: PushEnvelope.SealingError.tooLarge) {
            try sealed(Data(repeating: 0x20, count: 6_093))
        }
    }

    @Test("A request ID that isn't 16 bytes is refused", arguments: [0, 15, 17])
    func aRequestIDOfAnotherSizeIsRefused(byteCount: Int) {
        #expect(throws: PushEnvelope.SealingError.invalidRequestID) {
            try envelope.seal(json, requestID: Data(count: byteCount), to: server.serverKey(7))
        }
    }

    @Test func eachSealHasAFreshEncapsulatedKey() throws {
        let first = try sealed().body
        let second = try sealed().body

        #expect(first[2..<34] != second[2..<34])
    }
}
