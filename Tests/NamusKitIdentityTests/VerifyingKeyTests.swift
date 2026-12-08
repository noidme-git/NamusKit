import Foundation
import NamusKitIdentity
import Testing

struct VerifyingKeyTests {
    @Test("RFC 8032's signatures verify", .tags(.knownAnswer), arguments: Vectors.ed25519)
    func knownSignaturesVerify(vector: Ed25519Vector) throws {
        let verifyingKey = try VerifyingKey(rawRepresentation: Data(hex: vector.publicKey))
        let signature = try Signature(rawRepresentation: Data(hex: vector.signature))
        let message = try Data(hex: vector.message)
        #expect(verifyingKey.isValidSignature(signature, for: message))
    }

    @Test("A signature over a changed message doesn't verify")
    func changedMessageFails() throws {
        let vector = Vectors.rfc8032Test2
        let verifyingKey = try VerifyingKey(rawRepresentation: Data(hex: vector.publicKey))
        let signature = try Signature(rawRepresentation: Data(hex: vector.signature))
        var message = try Data(hex: vector.message)
        message[0] ^= 0x01
        #expect(verifyingKey.isValidSignature(signature, for: message) == false)
        #expect(verifyingKey.isValidSignature(signature, for: message + Data([0])) == false)
    }

    @Test("A signature with any byte changed doesn't verify", arguments: 0 ..< 64)
    func changedSignatureFails(index: Int) throws {
        let vector = Vectors.rfc8032Test1
        let verifyingKey = try VerifyingKey(rawRepresentation: Data(hex: vector.publicKey))
        var bytes = try Data(hex: vector.signature)
        bytes[index] ^= 0x01
        let signature = try Signature(rawRepresentation: bytes)
        #expect(verifyingKey.isValidSignature(signature, for: Data()) == false)
    }

    @Test("Another key's signature doesn't verify")
    func otherKeysSignatureFails() throws {
        let message = Data("hello".utf8)
        let signature = try SigningKey().signature(for: message)
        #expect(SigningKey().verifyingKey.isValidSignature(signature, for: message) == false)
    }

    // MARK: Which keys it takes

    @Test("Curve points at the edges of the canonical range are taken as they are",
          arguments: Vectors.edgeVerifyingKeys)
    func edgeKeysAreTaken(hex: String) throws {
        let bytes = try Data(hex: hex)
        let verifyingKey = try VerifyingKey(rawRepresentation: bytes)
        #expect(verifyingKey.rawRepresentation == bytes)
        #expect(try VerifyingKey(base64URLEncoded: bytes.unpaddedBase64URL) == verifyingKey)
    }

    @Test("Small-order, non-canonical or wrongly sized encodings are refused as bytes, text and JSON",
          arguments: Vectors.unsafeVerifyingKeys)
    func unsafeKeysAreRefused(key: UnsafeKey) throws {
        let bytes = try Data(hex: key.hex)
        #expect(throws: IdentityError.invalidKey) {
            try VerifyingKey(rawRepresentation: bytes)
        }
        #expect(throws: IdentityError.invalidKey) {
            try VerifyingKey(base64URLEncoded: bytes.unpaddedBase64URL)
        }
        let json = Data(#"["\#(bytes.unpaddedBase64URL)"]"#.utf8)
        let error = try #require(throws: DecodingError.self) {
            try JSONDecoder().decode([VerifyingKey].self, from: json)
        }
        guard case .dataCorrupted(let context) = error else {
            Issue.record("Expected dataCorrupted, got \(error)")
            return
        }
        #expect(context.underlyingError as? IdentityError == .invalidKey)
    }

    @Test("A signature with R the identity point and S zero verifies under no key it takes")
    func universalSignatureNeverVerifies() throws {
        let signature = try Signature(rawRepresentation: Data(hex: Vectors.universalSignature))
        var keys = try Vectors.ed25519.map { try VerifyingKey(rawRepresentation: Data(hex: $0.publicKey)) }
        keys += try Vectors.edgeVerifyingKeys.map { try VerifyingKey(rawRepresentation: Data(hex: $0)) }
        keys.append(SigningKey().verifyingKey)
        for key in keys {
            for index in 0 ..< 16 {
                #expect(key.isValidSignature(signature, for: Data("message \(index)".utf8)) == false,
                        "Verified under \(key)")
            }
        }
    }

    // MARK: Forms

    @Test("Its text form is the key in unpadded base64url, both ways", .tags(.knownAnswer))
    func textForm() throws {
        let verifyingKey = try VerifyingKey(rawRepresentation: Data(hex: Vectors.rfc8032Test1.publicKey))
        #expect(verifyingKey.base64URLEncodedString() == Vectors.rfc8032Test1PublicKeyText)
        #expect(verifyingKey.description == Vectors.rfc8032Test1PublicKeyText)
        let decoded = try VerifyingKey(base64URLEncoded: Vectors.rfc8032Test1PublicKeyText)
        #expect(decoded == verifyingKey)
    }

    @Test("Text that isn't canonical unpadded base64url of 32 bytes is refused", arguments: [
        "11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo=", // padded
        "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo", // the standard alphabet's slash
        "11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURp", // stray bits in the last character
        "11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHUR", // one character short
        " 11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo", // a leading space
        "hSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmoA", // 44 characters: more than 32 bytes
        ""
    ])
    func nonCanonicalTextIsRefused(text: String) {
        #expect(throws: IdentityError.invalidKey) {
            try VerifyingKey(base64URLEncoded: text)
        }
    }

    @Test("Its Codable form is its base64url string")
    func codableForm() throws {
        let verifyingKey = try VerifyingKey(rawRepresentation: Data(hex: Vectors.rfc8032Test1.publicKey))
        let json = try JSONEncoder().encode([verifyingKey])
        #expect(String(bytes: json, encoding: .utf8) == #"["\#(Vectors.rfc8032Test1PublicKeyText)"]"#)
        #expect(try JSONDecoder().decode([VerifyingKey].self, from: json) == [verifyingKey])
    }

    @Test("Decoding a string that isn't a key throws a decoding error that carries the reason")
    func decodingAMalformedKeyFails() throws {
        let json = Data(#"["not a key"]"#.utf8)
        let error = try #require(throws: DecodingError.self) {
            try JSONDecoder().decode([VerifyingKey].self, from: json)
        }
        guard case .dataCorrupted(let context) = error else {
            Issue.record("Expected dataCorrupted, got \(error)")
            return
        }
        #expect(context.underlyingError as? IdentityError == .invalidKey)
    }
}
