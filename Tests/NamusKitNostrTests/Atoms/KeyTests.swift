import Foundation
@testable import NamusKitNostr
import Testing

struct KeyTests {
    /// One of BIP-340's signing vectors.
    struct SigningVector: Sendable {
        let secretKey: String
        let publicKey: String
        let auxiliaryRandomness: String
        let message: String
        let signature: String
    }

    /// BIP-340's signing vectors 0 and 1.
    static let signingVectors = [
        SigningVector(
            secretKey: "0000000000000000000000000000000000000000000000000000000000000003",
            publicKey: "f9308a019258c31049344f85f89d5229b531c845836f99b08601f113bce036f9",
            auxiliaryRandomness: "0000000000000000000000000000000000000000000000000000000000000000",
            message: "0000000000000000000000000000000000000000000000000000000000000000",
            signature: "e907831f80848d1069a5371b402410364bdf1c5f8307b0084c55f1ce2dca8215"
                + "25f66a4a85ea8b71e482a74f382d2ce5ebeee8fdb2172f477df4900d310536c0"
        ),
        SigningVector(
            secretKey: "b7e151628aed2a6abf7158809cf4f3c762e7160f38b4da56a784d9045190cfef",
            publicKey: "dff1d77f2a671c5f36183726db2341be58feae1da2deced843240f7b502ba659",
            auxiliaryRandomness: "0000000000000000000000000000000000000000000000000000000000000001",
            message: "243f6a8885a308d313198a2e03707344a4093822299f31d0082efa98ec4e6c89",
            signature: "6896bd60eeae296db48a229ff71dfe071bde413e6d43f917dc8dcf8c78de3341"
                + "8906d11ac976abccb20b091292bff4ea897efcb639ea871cfa95f6de339e4b0a"
        )
    ]

    @Test(arguments: signingVectors)
    func signsAsBIP340Publishes(vector: SigningVector) throws {
        let key = try PrivateKey(hexEncoded: vector.secretKey)
        #expect(key.publicKey.hexEncodedString() == vector.publicKey)

        let message = try bytes(vector.message)
        let signature = key.signature(for: message, auxiliaryRandomness: Array(try bytes(vector.auxiliaryRandomness)))
        #expect(signature.hexEncodedString() == vector.signature)
        #expect(key.publicKey.isValidSignature(signature, for: message))
    }

    /// BIP-340's verification vector 4, a valid signature made by another implementation, and the same signature
    /// with one bit changed.
    @Test func verifiesAPublishedSignatureAndRefusesAChangedOne() throws {
        let key = try PublicKey(hexEncoded: "d69c3509bb99e412e68b0fe8544e72837dfa30746d8be2aa65975f29d22dc7b9")
        let message = try bytes("4df3c3f68fcc83b27e9d42c90431a72499f17875c81a599b566c9889b9696703")
        let signature = try SchnorrSignature(hexEncoded:
            "00000000000000000000003b78ce563f89a0ed9414f5aa28ad0d96d6795f9c63"
                + "76afb1548af603b3eb45c9f8207dee1060cb71c04e80f593060b07d28308d7f4"
        )
        #expect(key.isValidSignature(signature, for: message))

        var changed = signature.rawRepresentation
        changed[63] ^= 1
        #expect(!key.isValidSignature(try SchnorrSignature(rawRepresentation: changed), for: message))
    }

    @Test func aFreshSignatureVerifiesOnlyForItsMessageAndKey() {
        let message = Data("a message".utf8)
        let signature = alice.signature(for: message)

        #expect(alice.publicKey.isValidSignature(signature, for: message))
        #expect(!alice.publicKey.isValidSignature(signature, for: Data("another message".utf8)))
        #expect(!bob.publicKey.isValidSignature(signature, for: message))
    }

    @Test(arguments: [
        "0000000000000000000000000000000000000000000000000000000000000000",
        "fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141",
        "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
        "00000000000000000000000000000000000000000000000000000000000001",
        "000000000000000000000000000000000000000000000000000000000000000001",
        "not hex at all"
    ])
    func refusesWhatIsntAPrivateKey(hex: String) {
        #expect(throws: NostrError.invalidKey) {
            try PrivateKey(hexEncoded: hex)
        }
    }

    @Test(arguments: [
        // BIP-340 vector 5: no point on the curve has this x coordinate.
        "eefdea4cdb677750a420fee807eacf21eb9898ae79b9768766e4faa04a2d4a34",
        // BIP-340 vector 14: beyond the field.
        "fffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc30",
        "f9308a019258c31049344f85f89d5229b531c845836f99b08601f113bce036",
        ""
    ])
    func refusesWhatIsntAPublicKey(hex: String) {
        #expect(throws: NostrError.invalidKey) {
            try PublicKey(hexEncoded: hex)
        }
    }

    @Test func aPrivateKeyReadsBackFromItsBytes() throws {
        let restored = try PrivateKey(rawRepresentation: alice.rawRepresentation)
        #expect(restored.publicKey == alice.publicKey)
        #expect(restored.rawRepresentation == alice.rawRepresentation)
    }

    @Test func newKeysAreRandom() {
        #expect(PrivateKey().rawRepresentation != PrivateKey().rawRepresentation)
    }

    @Test func aPrivateKeyNeverShowsItself() {
        let key = alice
        let hex = key.rawRepresentation.map { String(format: "%02x", $0) }.joined()
        var dumped = ""
        dump(key, to: &dumped)

        for text in ["\(key)", String(reflecting: key), dumped, key.publicKey.description] {
            #expect(!text.contains(hex))
        }
        #expect("\(key)" == "PrivateKey(redacted)")
    }

    @Test func aPublicKeyIsCodableAsItsHex() throws {
        let data = try JSONEncoder().encode([alice.publicKey])
        #expect(String(bytes: data, encoding: .utf8) == "[\"\(alice.publicKey.hexEncodedString())\"]")
        #expect(try JSONDecoder().decode([PublicKey].self, from: data) == [alice.publicKey])
    }

    @Test func aSignatureNeedsSixtyFourBytes() {
        #expect(throws: NostrError.invalidSignature) {
            try SchnorrSignature(rawRepresentation: Data(count: 63))
        }
    }
}
