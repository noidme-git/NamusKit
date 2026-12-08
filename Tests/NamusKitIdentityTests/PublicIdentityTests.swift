import Foundation
import NamusKitIdentity
import Testing

struct PublicIdentityTests {
    let publicIdentity: PublicIdentity

    init() throws {
        publicIdentity = try knownIdentity().publicIdentity
    }

    /// The raw form of the known identity: format version 1, RFC 8032 test 1's key, then Alice's.
    var expectedRawForm: Data {
        get throws {
            try Data([1]) + Data(hex: Vectors.rfc8032Test1.publicKey) + Data(hex: Vectors.alicePublicKey)
        }
    }

    @Test("Its raw form is the format version, the verifying key, then the agreement key, and reads back")
    func rawForm() throws {
        let expected = try expectedRawForm
        #expect(publicIdentity.rawRepresentation == expected)
        #expect(try PublicIdentity(rawRepresentation: expected) == publicIdentity)
    }

    @Test("Its text form is the raw form in unpadded base64url, both ways", .tags(.knownAnswer))
    func textForm() throws {
        #expect(publicIdentity.base64URLEncodedString() == Vectors.publicIdentityText)
        #expect(publicIdentity.base64URLEncodedString().count == 87)
        #expect(publicIdentity.description == Vectors.publicIdentityText)
        #expect(try PublicIdentity(base64URLEncoded: Vectors.publicIdentityText) == publicIdentity)
    }

    @Test("Its Codable form is its text form", .tags(.knownAnswer))
    func codableForm() throws {
        let json = #"["\#(Vectors.publicIdentityText)"]"#
        let encoded = try JSONEncoder().encode([publicIdentity])
        #expect(String(bytes: encoded, encoding: .utf8) == json)
        #expect(try JSONDecoder().decode([PublicIdentity].self, from: Data(json.utf8)) == [publicIdentity])
    }

    @Test("A format version it doesn't read is reported as unsupported, as bytes, text and JSON",
          arguments: [UInt8(0), 2, 0xFF])
    func unknownVersionIsUnsupported(version: UInt8) throws {
        var bytes = try expectedRawForm
        bytes[bytes.startIndex] = version
        #expect(throws: IdentityError.unsupportedVersion) {
            try PublicIdentity(rawRepresentation: bytes)
        }
        #expect(throws: IdentityError.unsupportedVersion) {
            try PublicIdentity(base64URLEncoded: bytes.unpaddedBase64URL)
        }
        let json = Data(#"["\#(bytes.unpaddedBase64URL)"]"#.utf8)
        let error = try #require(throws: DecodingError.self) {
            try JSONDecoder().decode([PublicIdentity].self, from: json)
        }
        guard case .dataCorrupted(let context) = error else {
            Issue.record("Expected dataCorrupted, got \(error)")
            return
        }
        #expect(context.underlyingError as? IdentityError == .unsupportedVersion)
    }

    @Test("A verifying key's text where a public identity belongs is reported as an unsupported version too")
    func verifyingKeyTextIsUnsupported() throws {
        // RFC 8032 test 1's key starts with 0xD7, which isn't a format version, so the error alone doesn't mean the
        // text came from a newer version.
        let keyText = try Data(hex: Vectors.rfc8032Test1.publicKey).unpaddedBase64URL
        #expect(keyText.count == 43)
        #expect(throws: IdentityError.unsupportedVersion) {
            try PublicIdentity(base64URLEncoded: keyText)
        }
    }

    @Test("Raw bytes of the wrong length are refused", arguments: [0, 1, 33, 64, 66])
    func wrongLengthIsRefused(length: Int) throws {
        let bytes = try (expectedRawForm + Data([0])).prefix(length)
        #expect(throws: IdentityError.invalidKey) {
            try PublicIdentity(rawRepresentation: bytes)
        }
    }

    @Test("A weak agreement half is refused, as bytes and JSON")
    func weakAgreementHalfIsRefused() throws {
        let bytes = try Data([1]) + Data(hex: Vectors.rfc8032Test1.publicKey) + Data(count: 32)
        #expect(throws: IdentityError.invalidKey) {
            try PublicIdentity(rawRepresentation: bytes)
        }
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode([PublicIdentity].self, from: Data(#"["\#(bytes.unpaddedBase64URL)"]"#.utf8))
        }
    }

    @Test("A small-order verifying half is refused, as bytes and text")
    func smallOrderVerifyingHalfIsRefused() throws {
        let identityPoint = Data([1]) + Data(count: 31)
        let bytes = try Data([1]) + identityPoint + Data(hex: Vectors.alicePublicKey)
        #expect(throws: IdentityError.invalidKey) {
            try PublicIdentity(rawRepresentation: bytes)
        }
        #expect(throws: IdentityError.invalidKey) {
            try PublicIdentity(base64URLEncoded: bytes.unpaddedBase64URL)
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
