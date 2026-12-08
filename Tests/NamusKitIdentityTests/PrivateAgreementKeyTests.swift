import CryptoKit
import Foundation
@testable import NamusKitIdentity
import Testing

struct PrivateAgreementKeyTests {
    @Test("A private key gives the public key RFC 7748 lists", .tags(.knownAnswer), arguments: zip(
        [Vectors.alicePrivateKey, Vectors.bobPrivateKey],
        [Vectors.alicePublicKey, Vectors.bobPublicKey]
    ))
    func privateKeyGivesKnownPublicKey(privateKey: String, publicKey: String) throws {
        let key = try PrivateAgreementKey(rawRepresentation: Data(hex: privateKey))
        let expected = try Data(hex: publicKey)
        #expect(key.publicKey.rawRepresentation == expected)
    }

    @Test("Both sides agree the key HKDF gives for RFC 7748's shared secret", .tags(.knownAnswer))
    func sharedKeyMatchesKnownAnswer() throws {
        let alice = try PrivateAgreementKey(rawRepresentation: Data(hex: Vectors.alicePrivateKey))
        let bob = try PrivateAgreementKey(rawRepresentation: Data(hex: Vectors.bobPrivateKey))
        let info = Data("example".utf8)
        let expected = try Data(hex: Vectors.sharedKeyForExample)
        #expect(try alice.sharedKey(with: bob.publicKey, info: info).rawRepresentation == expected)
        #expect(try bob.sharedKey(with: alice.publicKey, info: info).rawRepresentation == expected)
    }

    @Test("A salt goes into HKDF as RFC 5869 says", .tags(.knownAnswer))
    func saltedSharedKeyMatchesKnownAnswer() throws {
        let alice = try PrivateAgreementKey(rawRepresentation: Data(hex: Vectors.alicePrivateKey))
        let bob = try PrivateAgreementKey(rawRepresentation: Data(hex: Vectors.bobPrivateKey))
        let key = try alice.sharedKey(with: bob.publicKey, info: Data("example".utf8), salt: Data("salt".utf8))
        let expected = try Data(hex: Vectors.saltedSharedKeyForExample)
        #expect(key.rawRepresentation == expected)
    }

    @Test("New keys agree on the same key both ways")
    func newKeysAgree() throws {
        let first = PrivateAgreementKey()
        let second = PrivateAgreementKey()
        let info = Data("chat".utf8)
        let one = try first.sharedKey(with: second.publicKey, info: info)
        let other = try second.sharedKey(with: first.publicKey, info: info)
        #expect(one.rawRepresentation == other.rawRepresentation)
    }

    @Test("Different info gives unrelated keys")
    func infoSeparatesPurposes() throws {
        let first = PrivateAgreementKey()
        let second = PrivateAgreementKey()
        let chat = try first.sharedKey(with: second.publicKey, info: Data("chat".utf8))
        let calls = try first.sharedKey(with: second.publicKey, info: Data("calls".utf8))
        #expect(chat.rawRepresentation != calls.rawRepresentation)
    }

    @Test("A third key agrees a different key")
    func thirdKeyGetsADifferentKey() throws {
        let first = PrivateAgreementKey()
        let second = PrivateAgreementKey()
        let third = PrivateAgreementKey()
        let info = Data("chat".utf8)
        let shared = try first.sharedKey(with: second.publicKey, info: info)
        let other = try third.sharedKey(with: second.publicKey, info: info)
        #expect(shared.rawRepresentation != other.rawRepresentation)
    }

    @Test("An all-zero shared secret is refused")
    func allZeroSecretIsRefused() throws {
        // Built around the public initialiser's checks on purpose: no key from outside can be this one.
        let zeroPoint = PublicAgreementKey(try Curve25519.KeyAgreement.PublicKey(rawRepresentation: Data(count: 32)))
        #expect(throws: IdentityError.invalidKey) {
            try PrivateAgreementKey().sharedKey(with: zeroPoint, info: Data())
        }
    }

    @Test("A key rebuilt from its raw bytes is the same key")
    func rawRoundTrip() throws {
        let key = PrivateAgreementKey()
        let rebuilt = try PrivateAgreementKey(rawRepresentation: key.rawRepresentation)
        #expect(rebuilt.rawRepresentation == key.rawRepresentation)
        #expect(rebuilt.publicKey == key.publicKey)
    }

    @Test("Raw bytes of the wrong length are refused", arguments: [0, 16, 31, 33, 64])
    func wrongLengthIsRefused(length: Int) {
        #expect(throws: IdentityError.invalidKey) {
            try PrivateAgreementKey(rawRepresentation: Data(repeating: 9, count: length))
        }
    }

    @Test("Its descriptions and mirror never show the key")
    func descriptionsHideTheKey() throws {
        let raw = try Data(hex: Vectors.alicePrivateKey)
        let key = try PrivateAgreementKey(rawRepresentation: raw)
        expectRedacted(key, hiding: raw)
        #expect(key.description == "PrivateAgreementKey(redacted)")
    }
}
