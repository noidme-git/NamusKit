import Foundation
import NamusKitIdentity
import Testing

struct PublicAgreementKeyTests {
    @Test("Honest keys are taken as they are", arguments: [
        Vectors.alicePublicKey, Vectors.bobPublicKey, Vectors.largestSafeAgreementKey
    ])
    func honestKeysAreTaken(hex: String) throws {
        let bytes = try Data(hex: hex)
        let key = try PublicAgreementKey(rawRepresentation: bytes)
        #expect(key.rawRepresentation == bytes)
    }

    @Test("Weak, non-canonical or wrongly sized encodings are refused", arguments: Vectors.unsafeAgreementKeys)
    func unsafeKeysAreRefused(key: UnsafeAgreementKey) throws {
        let bytes = try Data(hex: key.hex)
        #expect(throws: IdentityError.invalidKey) {
            try PublicAgreementKey(rawRepresentation: bytes)
        }
    }

    @Test("Its text form is the key in unpadded base64url, both ways", .tags(.knownAnswer))
    func textForm() throws {
        let key = try PublicAgreementKey(rawRepresentation: Data(hex: Vectors.alicePublicKey))
        #expect(key.base64URLEncodedString() == Vectors.alicePublicKeyText)
        #expect(key.description == Vectors.alicePublicKeyText)
        #expect(try PublicAgreementKey(base64URLEncoded: Vectors.alicePublicKeyText) == key)
    }

    @Test("Text of a weak key is refused")
    func textOfAWeakKeyIsRefused() {
        let zero = String(repeating: "A", count: 43)
        #expect(throws: IdentityError.invalidKey) {
            try PublicAgreementKey(base64URLEncoded: zero)
        }
    }

    @Test("Its Codable form round-trips as a base64url string")
    func codableRoundTrip() throws {
        let key = PrivateAgreementKey().publicKey
        let json = try JSONEncoder().encode([key])
        #expect(String(bytes: json, encoding: .utf8) == #"["\#(key.base64URLEncodedString())"]"#)
        #expect(try JSONDecoder().decode([PublicAgreementKey].self, from: json) == [key])
    }

    @Test("Equal keys hash alike")
    func equalKeysHashAlike() throws {
        let first = try PublicAgreementKey(rawRepresentation: Data(hex: Vectors.alicePublicKey))
        let second = try PublicAgreementKey(base64URLEncoded: Vectors.alicePublicKeyText)
        #expect(Set([first, second]).count == 1)
    }
}
