import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitNostr
import Testing

/// A Nostr key kept in NamusKitIdentity's `KeyRing`: its stored form, format 1 and its 32 bytes, and a ring of its own
/// beside the app's other keys. In memory, never the keychain.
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

    // MARK: In a ring

    @Test func aRingMakesTheNostrKeyOnceAndKeepsItAsFormatOneAndItsBytes() async throws {
        let secrets = InMemorySecretStore()
        let ring = KeyRing<PrivateKey>(secrets: secrets, namespace: "nostr-keys")

        let made = try await ring.loadOrCreate(named: "main")
        let again = try await ring.loadOrCreate(named: "main")

        #expect(again.publicKey == made.publicKey)
        #expect(secrets.load("nostr-keys/main") == Data([1]) + made.rawRepresentation)
    }

    @Test func aKeyKeptBeforeOpensFromTheRing() async throws {
        let secrets = InMemorySecretStore()
        let ring = KeyRing<PrivateKey>(secrets: secrets, namespace: "nostr-keys")
        let key = try PrivateKey(hexEncoded: Self.secretKey)
        try await ring.save(key, named: "main")

        let reopened = KeyRing<PrivateKey>(secrets: secrets, namespace: "nostr-keys")
        let loaded = try #require(try await reopened.load(named: "main"))
        #expect(loaded.publicKey.hexEncodedString() == Self.publicKey)
    }

    @Test func theNostrKeysRingAndAnIdentitysRingKeepApartInOneStore() async throws {
        let secrets = InMemorySecretStore()
        let nostrKeys = KeyRing<PrivateKey>(secrets: secrets, namespace: "nostr-keys")
        let identities = KeyRing<Identity>(secrets: secrets, namespace: "identities")

        let nostrKey = try await nostrKeys.create(named: "main")
        let identity = try await identities.create(named: "main")

        #expect(try await nostrKeys.load(named: "main")?.publicKey == nostrKey.publicKey)
        #expect(try await identities.load(named: "main")?.fingerprint == identity.fingerprint)
        #expect(try await nostrKeys.names() == ["main"])
    }

    @Test func anotherKindOfKeyStoredWhereTheNostrKeyBelongsIsntTakenForIt() async throws {
        let secrets = InMemorySecretStore()
        _ = try await KeyRing<Identity>(secrets: secrets, namespace: "keys").create(named: "main")

        await #expect(throws: IdentityError.malformedStoredData) {
            try await KeyRing<PrivateKey>(secrets: secrets, namespace: "keys").load(named: "main")
        }
    }
}
