import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitNostr
import Testing

/// A Nostr key kept in NamusKitIdentity's `KeyRing`: made once and kept as its stored form, opened again, and in a ring
/// of its own beside the app's other keys. In memory, never the keychain.
@Suite(.timeLimit(.minutes(1)))
struct PrivateKeyRingTests {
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
        let key = try PrivateKey(hexEncoded: PrivateKeyStorageTests.secretKey)
        try await ring.save(key, named: "main")

        let reopened = KeyRing<PrivateKey>(secrets: secrets, namespace: "nostr-keys")
        let loaded = try #require(try await reopened.load(named: "main"))
        #expect(loaded.publicKey.hexEncodedString() == PrivateKeyStorageTests.publicKey)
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
