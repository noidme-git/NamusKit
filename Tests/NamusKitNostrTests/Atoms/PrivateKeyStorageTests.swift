import Foundation
import NamusKitIdentity
import NamusKitNostr
import Testing

/// A Nostr key's stored form, as NamusKitIdentity's `KeyRing` keeps it: format 1 and its 32 bytes.
/// `PrivateKeyRingTests` keeps it in a ring.
@Suite(.timeLimit(.minutes(1)))
struct PrivateKeyStorageTests {
    /// BIP-340's signing vector 1: a secret key and its public key.
    static let secretKey = "b7e151628aed2a6abf7158809cf4f3c762e7160f38b4da56a784d9045190cfef"
    static let publicKey = "dff1d77f2a671c5f36183726db2341be58feae1da2deced843240f7b502ba659"

    // MARK: The stored form

    @Test func aKeysStoredFormIsItsThirtyTwoBytesAfterFormatOne() throws {
        let key = try PrivateKey(hexEncoded: Self.secretKey)

        #expect(PrivateKey.storedFormat == 1)
        #expect(key.storedBytes == (try bytes(Self.secretKey)))
    }

    @Test func aStoredKeyOpensWithItsPublicKey() throws {
        let key = try PrivateKey(storedBytes: try bytes(Self.secretKey))

        #expect(key.publicKey.hexEncodedString() == Self.publicKey)
    }

    @Test func aGeneratedKeyOpensFromItsStoredForm() throws {
        let key = PrivateKey.generate()

        #expect(try PrivateKey(storedBytes: key.storedBytes).publicKey == key.publicKey)
        #expect(PrivateKey.generate().publicKey != key.publicKey)
    }

    @Test(arguments: [0, 31, 33, 64])
    func aStoredFormOfTheWrongLengthDoesntOpen(byteCount: Int) {
        #expect(throws: IdentityError.malformedStoredData) {
            try PrivateKey(storedBytes: Data(repeating: 7, count: byteCount))
        }
    }

    /// Zero, and a number past the curve's order: 32 bytes that aren't a secp256k1 key.
    @Test(arguments: [Data(repeating: 0, count: 32), Data(repeating: 0xFF, count: 32)])
    func thirtyTwoBytesThatArentAKeyDontOpen(stored: Data) {
        #expect(throws: IdentityError.malformedStoredData) { try PrivateKey(storedBytes: stored) }
    }
}
