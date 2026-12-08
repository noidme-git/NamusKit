import Foundation
import Testing

extension Tag {
    /// Checks against published test vectors or independently computed answers; a failure means a format changed.
    @Tag static var knownAnswer: Self
}

extension Data {
    /// Bytes from hexadecimal, for test vectors. A malformed literal fails the test that reads it.
    init(hex: String) throws {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = try #require(hex.index(index, offsetBy: 2, limitedBy: hex.endIndex), "Odd number of digits")
            bytes.append(try #require(UInt8(hex[index ..< next], radix: 16), "Not hexadecimal"))
            index = next
        }
        self.init(bytes)
    }

    /// The bytes in unpadded base64url, written with Foundation so the kit's text forms aren't checked against
    /// themselves.
    var unpaddedBase64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// One Ed25519 test from RFC 8032, section 7.1.
struct Ed25519Vector: Sendable, CustomTestStringConvertible {
    let name: String
    let seed: String
    let publicKey: String
    let message: String
    let signature: String

    var testDescription: String { name }
}

/// An encoding a public key must refuse, and why.
struct UnsafeKey: Sendable, CustomTestStringConvertible {
    let reason: String
    let hex: String

    var testDescription: String { reason }
}

/// Published test vectors, and answers computed for this kit's constructions with an independent HKDF and SHA-256
/// (Python's hmac and hashlib) over them.
enum Vectors {
    // MARK: Ed25519, RFC 8032 section 7.1

    static let rfc8032Test1 = Ed25519Vector(
        name: "RFC 8032 test 1",
        seed: "9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60",
        publicKey: "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a",
        message: "",
        signature: """
            e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46b\
            d25bf5f0595bbe24655141438e7a100b
            """
    )

    static let rfc8032Test2 = Ed25519Vector(
        name: "RFC 8032 test 2",
        seed: "4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb",
        publicKey: "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c",
        message: "72",
        signature: """
            92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c\
            387b2eaeb4302aeeb00d291612bb0c00
            """
    )

    static let ed25519 = [rfc8032Test1, rfc8032Test2]

    /// RFC 8032 test 1's public key in unpadded base64url.
    static let rfc8032Test1PublicKeyText = "11qYAYKxCrfVS_7TyWQHOg7hcvPapiMlrwIaaPcHURo"

    /// RFC 8032 test 1's signature in unpadded base64url.
    static let rfc8032Test1SignatureText =
        "5VZDAMNgrHKQhuLMgG6CioSHfx645dl02HPgZSJJAVVfuIIVkKM7rMYeOXAc-bRr0lv18FlbviRlUUFDjnoQCw"

    /// Curve points of large order whose encodings sit at the edges of what a verifying key takes; checked with the
    /// RFC 8032 reference code's point decoding.
    static let edgeVerifyingKeys = [
        "0300000000000000000000000000000000000000000000000000000000000000", // y = 3
        "0300000000000000000000000000000000000000000000000000000000000080", // y = 3 with the sign bit set
        "eaffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f" // y = p - 3, the largest such y
    ]

    /// Encodings a verifying key must refuse: small order (libsodium's list, with and without the sign bit),
    /// non-canonical, wrong length.
    static let unsafeVerifyingKeys = [
        UnsafeKey(reason: "the identity point, order 1",
                  hex: "0100000000000000000000000000000000000000000000000000000000000000"),
        UnsafeKey(reason: "the identity point with the sign bit set",
                  hex: "0100000000000000000000000000000000000000000000000000000000000080"),
        UnsafeKey(reason: "zero, order 4",
                  hex: "0000000000000000000000000000000000000000000000000000000000000000"),
        UnsafeKey(reason: "zero with the sign bit set, order 4",
                  hex: "0000000000000000000000000000000000000000000000000000000000000080"),
        UnsafeKey(reason: "a point of order 8",
                  hex: "26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc05"),
        UnsafeKey(reason: "its negation, order 8",
                  hex: "26e8958fc2b227b045c3f489f2ef98f0d5dfac05d3c63339b13802886d53fc85"),
        UnsafeKey(reason: "the other point of order 8",
                  hex: "c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac037a"),
        UnsafeKey(reason: "the other point's negation, order 8",
                  hex: "c7176a703d4dd84fba3c0b760d10670f2a2053fa2c39ccc64ec7fd7792ac03fa"),
        UnsafeKey(reason: "p - 1, order 2",
                  hex: "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "p - 1 with the sign bit set",
                  hex: "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"),
        UnsafeKey(reason: "p, a second encoding of zero",
                  hex: "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "p + 1, a second encoding of the identity point",
                  hex: "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "p + 3, a second encoding of the point with y = 3",
                  hex: "f0ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "p + 3 with the sign bit set",
                  hex: "f0ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"),
        UnsafeKey(reason: "2^255 - 1, at or above p",
                  hex: "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "31 bytes",
                  hex: "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f70751"),
        UnsafeKey(reason: "33 bytes",
                  hex: "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a00")
    ]

    /// A signature whose R is the identity point and whose S is zero. Under the identity point it verifies every
    /// message, and under a point of order 8 one message in eight; under any key the kit takes it verifies none.
    static let universalSignature = "01" + String(repeating: "0", count: 126)

    // MARK: X25519, RFC 7748 section 6.1

    static let alicePrivateKey = "77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a"
    static let alicePublicKey = "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a"
    static let bobPrivateKey = "5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb"
    static let bobPublicKey = "de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f"

    /// Alice's public key in unpadded base64url.
    static let alicePublicKeyText = "hSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmo"

    /// HKDF-SHA256 over RFC 7748's shared secret, info "example", no salt.
    static let sharedKeyForExample = "4c9cffae2b738f2ca8384952a31f3beb4ca068ba4f2335328c0481b91db175b0"

    /// HKDF-SHA256 over RFC 7748's shared secret, info "example", salt "salt".
    static let saltedSharedKeyForExample = "259e9ae27d08efca970126306084d0c82139a41227f7cb087e69ffb4d229f74e"

    /// The largest canonical value that isn't of small order: p - 2.
    static let largestSafeAgreementKey = "ebffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"

    /// Encodings a public agreement key must refuse: small order (libsodium's list), non-canonical, wrong length.
    static let unsafeAgreementKeys = [
        UnsafeKey(reason: "zero, order 4",
                  hex: "0000000000000000000000000000000000000000000000000000000000000000"),
        UnsafeKey(reason: "one, order 1",
                  hex: "0100000000000000000000000000000000000000000000000000000000000000"),
        UnsafeKey(reason: "a point of order 8",
                  hex: "e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800"),
        UnsafeKey(reason: "the other point of order 8",
                  hex: "5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157"),
        UnsafeKey(reason: "p - 1, order 2",
                  hex: "ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "p, a second encoding of zero",
                  hex: "edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "p + 1, a second encoding of one",
                  hex: "eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "2^255 - 1, at or above p",
                  hex: "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        UnsafeKey(reason: "Alice's key with the top bit set",
                  hex: "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4eea"),
        UnsafeKey(reason: "zero with the top bit set",
                  hex: "0000000000000000000000000000000000000000000000000000000000000080"),
        UnsafeKey(reason: "31 bytes",
                  hex: "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e"),
        UnsafeKey(reason: "33 bytes",
                  hex: "8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a00")
    ]

    /// HKDF-SHA256 over RFC 7748's shared secret, no salt, info "identity-shared-keys-v1", the fingerprint of RFC 8032
    /// test 1's key with Alice's, the fingerprint of RFC 8032 test 2's key with Bob's, then "chat": the key from the
    /// first identity to the second.
    static let sharedKeyToBob = "5d143ba13ea73423d3faeff085da638692bfcff2f9befb2b1f682a1fc6c3b927"

    /// The same with the two fingerprints swapped: the key from the second identity to the first.
    static let sharedKeyToAlice = "d0fc569013c0baff9be5215b4e84e87bf79446a51f6b0e592779af853195ea24"

    // MARK: ChaCha20-Poly1305, RFC 8439 section 2.8.2

    static let chaChaKey = "808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f"
    static let chaChaNonce = "070000004041424344454647"
    static let chaChaAssociatedData = "50515253c0c1c2c3c4c5c6c7"
    static let chaChaPlaintext = """
        Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, \
        sunscreen would be it.
        """
    static let chaChaCiphertext = """
        d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b\
        1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc\
        3ff4def08e4b7a9de576d26586cec64b6116
        """
    static let chaChaTag = "1ae10b594f09e26a7e902ecbd0600691"

    // MARK: HKDF-SHA256 from the key 00 01 ... 1f

    /// Salt 00 ... 0c and info f0 ... f9, RFC 5869 test 1's.
    static let derivedKeyWithSaltAndInfo = "194109eabd17e0cb6c156d2bcbb8e54f9aa71ab5cdcf4a730b827c03ee4090f4"

    /// Info "messages", no salt.
    static let derivedKeyForMessages = "4524a0b4bd9f201ed2a9ec3a7a9cf8f88ed48e7649a5c5757c7bae85b4fee402"

    // MARK: HPKE, RFC 9180 appendix A.2.1: base mode, X25519, HKDF-SHA256, ChaCha20-Poly1305; first encryption

    static let hpkeInfo = "4f6465206f6e2061204772656369616e2055726e"
    static let hpkeRecipientPrivateKey = "8057991eef8f1f1af18f4a9491d16a1ce333f695d4db8e38da75975c4478e0fb"
    static let hpkeRecipientPublicKey = "4310ee97d88cc1f088a5576c77ab0cf5c3ac797f3d95139c6c84b5429c59662a"
    static let hpkeEncapsulatedKey = "1afa08d3dec047a643885163f1180476fa7ddb54c6a8029ea33f95796bf2ac4a"
    static let hpkeAssociatedData = "436f756e742d30"
    static let hpkePlaintext = "4265617574792069732074727574682c20747275746820626561757479"
    static let hpkeCiphertext =
        "1c5250d8034ec2b784ba2cfd69dbdb8af406cfe3ff938e131f0def8c8b60b4db21993c62ce81883d2dd1b51a28"

    // MARK: This kit's sealed formats, sealed by an independent HPKE implementation with RFC 9180's ephemeral key

    /// Format 1: HPKE base mode with info "sealed-message-v1" to RFC 9180's recipient key, associated data
    /// "Count-0", message "Beauty is truth, truth beauty".
    static let sealedMessage = """
        011afa08d3dec047a643885163f1180476fa7ddb54c6a8029ea33f95796bf2ac4a3b23b920af3daf89d033323f27f61a\
        f4a78eba7450767f4dcda4a62d4f98e8e3834af1c051d049fe5b76504286
        """

    /// A signed message, format 1, with info "signed-message-v1" and associated data "Count-0", message "Beauty is
    /// truth, truth beauty", from the identity of RFC 8032 test 1's seed and Alice's key to the identity of RFC 8032
    /// test 2's seed and RFC 9180's recipient key. Its signature is RFC 8032's deterministic one.
    static let signedMessage = """
        011afa08d3dec047a643885163f1180476fa7ddb54c6a8029ea33f95796bf2ac4aab5f5ac4eaddd7e8948b639003937a\
        7f6ae48f5de7e8f799f5ccf7a9afdfdf0886bc36ec362a87d4e162d6893d75898a43a1e888272409e7c2a1a296c7525d\
        86e81703da1e3bdf2075923d72f84618cd9b6ce376c2bf31935dce071d20f6dd0c7baac41c7288c6568e228cd42c4dcd\
        eedb0f1e3f19f9b3ced888b35e79f18137e3780a686aa8ed0ac5787b43a9b26d1baa512e4e0b80f62918682d751c511d\
        6d51da63ec41673a1bff5fd1cc1759
        """

    /// The same signed content sealed on to the identity of RFC 8032 test 2's seed and Bob's key, as a recipient
    /// passing it on would.
    static let forwardedSignedMessage = """
        011afa08d3dec047a643885163f1180476fa7ddb54c6a8029ea33f95796bf2ac4a10951c8e8c2a05a9ee2e93fb01f3c3\
        8213bc677ba5cd3f431a91e8f820d31418d964f27c963aea9f9fdab4fd61127f51766642d54774c7bf837d5c09388b05\
        9dfce2a15379d1e4b49685506a429b7f972fba45a78974a6be6fd1c4fc9b220663a56d72a26d631a4ef55e0814ddf7a6\
        04d3eca063acc5db5b14a06b4363115c1af3c0e9b3206f44d4e3499028c60953da73d13fbc3cc5421c7fa44086f48984\
        b809bde3bc76d077356e4ddbd42eb4
        """

    // MARK: Fingerprints and public identities

    /// SHA-256 over "identity-fingerprint-v1", RFC 8032 test 1's public key and Alice's public key.
    static let fingerprintWithAlice = "78f223fe744ce88e31f552a8dd5a26436cf92c0e483771753a098b107982efbb"

    /// SHA-256 over "identity-fingerprint-v1", RFC 8032 test 1's public key and Bob's public key.
    static let fingerprintWithBob = "2b4dd1340bc85c6a3c94f1c261b8d9167199e7345a756d9d007c53bda28857bc"

    /// Format version 1, RFC 8032 test 1's public key, then Alice's, in unpadded base64url.
    static let publicIdentityText =
        "AddamAGCsQq31Uv-08lkBzoO4XLz2qYjJa8CGmj3B1EahSDwCYkwp1R0i33ctD73Wg2_Og0mOBr066SpjqqbTmo"
}
