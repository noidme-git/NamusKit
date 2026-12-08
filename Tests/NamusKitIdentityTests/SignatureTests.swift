import Foundation
import NamusKitIdentity
import Testing

struct SignatureTests {
    @Test("Bytes of the wrong length are refused", arguments: [0, 32, 63, 65, 128])
    func wrongLengthIsRefused(length: Int) {
        #expect(throws: IdentityError.invalidSignature) {
            try Signature(rawRepresentation: Data(repeating: 1, count: length))
        }
    }

    @Test("Its text form is the signature in unpadded base64url, both ways", .tags(.knownAnswer))
    func textForm() throws {
        let signature = try Signature(rawRepresentation: Data(hex: Vectors.rfc8032Test1.signature))
        #expect(signature.base64URLEncodedString() == Vectors.rfc8032Test1SignatureText)
        #expect(signature.description == Vectors.rfc8032Test1SignatureText)
        #expect(try Signature(base64URLEncoded: Vectors.rfc8032Test1SignatureText) == signature)
    }

    @Test("Text of a 32-byte value is refused")
    func textOfTheWrongLengthIsRefused() {
        #expect(throws: IdentityError.invalidSignature) {
            try Signature(base64URLEncoded: Vectors.rfc8032Test1PublicKeyText)
        }
    }

    @Test("Its Codable form round-trips as a base64url string")
    func codableRoundTrip() throws {
        let signature = try SigningKey().signature(for: Data("hello".utf8))
        let json = try JSONEncoder().encode([signature])
        #expect(String(bytes: json, encoding: .utf8) == #"["\#(signature.base64URLEncodedString())"]"#)
        #expect(try JSONDecoder().decode([Signature].self, from: json) == [signature])
    }
}
