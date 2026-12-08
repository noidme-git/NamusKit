import Foundation
import NamusKitIdentity
import Testing

struct PublicIdentityTests {
    let publicIdentity: PublicIdentity

    init() throws {
        publicIdentity = try knownIdentity().publicIdentity
    }

    @Test("Its raw form is the verifying key, then the agreement key, and reads back")
    func rawForm() throws {
        let expected = try Data(hex: Vectors.rfc8032Test1.publicKey) + Data(hex: Vectors.alicePublicKey)
        #expect(publicIdentity.rawRepresentation == expected)
        #expect(try PublicIdentity(rawRepresentation: expected) == publicIdentity)
    }

    @Test("Its text form is the raw form in unpadded base64url, both ways", .tags(.knownAnswer))
    func textForm() throws {
        #expect(publicIdentity.base64URLEncodedString() == Vectors.publicIdentityText)
        #expect(try PublicIdentity(base64URLEncoded: Vectors.publicIdentityText) == publicIdentity)
    }

    @Test("Its Codable form is an object with both keys as base64url strings", .tags(.knownAnswer))
    func codableForm() throws {
        let json = #"{"agreementKey":"\#(Vectors.alicePublicKeyText)","#
            + #""verifyingKey":"\#(Vectors.rfc8032Test1PublicKeyText)"}"#
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let encoded = try encoder.encode(publicIdentity)
        #expect(String(bytes: encoded, encoding: .utf8) == json)
        #expect(try JSONDecoder().decode(PublicIdentity.self, from: Data(json.utf8)) == publicIdentity)
    }

    @Test("JSON with a weak agreement key doesn't decode")
    func jsonWithAWeakKeyFails() {
        let zero = String(repeating: "A", count: 43)
        let json = #"{"agreementKey":"\#(zero)","verifyingKey":"\#(Vectors.rfc8032Test1PublicKeyText)"}"#
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(PublicIdentity.self, from: Data(json.utf8))
        }
    }

    @Test("Raw bytes of the wrong length are refused", arguments: [0, 32, 63, 65])
    func wrongLengthIsRefused(length: Int) throws {
        let bytes = try Data(hex: Vectors.rfc8032Test1.publicKey + Vectors.alicePublicKey + "00").prefix(length)
        #expect(throws: IdentityError.invalidKey) {
            try PublicIdentity(rawRepresentation: bytes)
        }
    }

    @Test("A weak agreement half is refused")
    func weakAgreementHalfIsRefused() throws {
        let bytes = try Data(hex: Vectors.rfc8032Test1.publicKey) + Data(count: 32)
        #expect(throws: IdentityError.invalidKey) {
            try PublicIdentity(rawRepresentation: bytes)
        }
    }

    @Test("Public identities with the same keys are equal and hash alike")
    func equalKeysMakeEqualIdentities() throws {
        let rebuilt = PublicIdentity(
            verifyingKey: publicIdentity.verifyingKey,
            agreementKey: publicIdentity.agreementKey
        )
        #expect(rebuilt == publicIdentity)
        #expect(Set([rebuilt, publicIdentity]).count == 1)
        #expect(publicIdentity != Identity().publicIdentity)
    }
}
