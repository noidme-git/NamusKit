import Foundation
import NamusKitIdentity
import Testing

struct SigningKeyTests {
    @Test("A seed gives the public key RFC 8032 lists", .tags(.knownAnswer), arguments: Vectors.ed25519)
    func seedGivesKnownVerifyingKey(vector: Ed25519Vector) throws {
        let signingKey = try SigningKey(rawRepresentation: Data(hex: vector.seed))
        let expected = try Data(hex: vector.publicKey)
        #expect(signingKey.verifyingKey.rawRepresentation == expected)
    }

    @Test("Its signatures verify with its verifying key")
    func signaturesVerify() throws {
        let signingKey = SigningKey()
        let message = Data("invite:2026-12-08".utf8)
        let signature = try signingKey.signature(for: message)
        #expect(signingKey.verifyingKey.isValidSignature(signature, for: message))
    }

    @Test("Signing a message twice gives two signatures that both verify")
    func signingTwiceGivesValidSignatures() throws {
        let signingKey = SigningKey()
        let message = Data("same message".utf8)
        let first = try signingKey.signature(for: message)
        let second = try signingKey.signature(for: message)
        #expect(signingKey.verifyingKey.isValidSignature(first, for: message))
        #expect(signingKey.verifyingKey.isValidSignature(second, for: message))
    }

    @Test("An empty message can be signed")
    func emptyMessageCanBeSigned() throws {
        let signingKey = SigningKey()
        let signature = try signingKey.signature(for: Data())
        #expect(signingKey.verifyingKey.isValidSignature(signature, for: Data()))
    }

    @Test("A key rebuilt from its seed is the same key")
    func seedRoundTrip() throws {
        let signingKey = SigningKey()
        let rebuilt = try SigningKey(rawRepresentation: signingKey.rawRepresentation)
        #expect(rebuilt.rawRepresentation == signingKey.rawRepresentation)
        #expect(rebuilt.verifyingKey == signingKey.verifyingKey)
    }

    @Test("New keys differ")
    func newKeysDiffer() {
        #expect(SigningKey().verifyingKey != SigningKey().verifyingKey)
    }

    @Test("A seed of the wrong length is refused", arguments: [0, 16, 31, 33, 64])
    func wrongSeedLengthIsRefused(length: Int) {
        #expect(throws: IdentityError.invalidKey) {
            try SigningKey(rawRepresentation: Data(repeating: 7, count: length))
        }
    }

    @Test("Its descriptions and mirror never show the seed")
    func descriptionsHideTheSeed() throws {
        let seed = try Data(hex: Vectors.rfc8032Test1.seed)
        let signingKey = try SigningKey(rawRepresentation: seed)
        expectRedacted(signingKey, hiding: seed)
        #expect(signingKey.description == "SigningKey(redacted)")
    }
}
