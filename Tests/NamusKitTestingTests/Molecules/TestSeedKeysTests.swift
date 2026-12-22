import Foundation
import NamusKitIdentity
import NamusKitNostr
import NamusKitTesting
import Testing

@Suite struct TestSeedKeysTests {
    @Test func aSeedGivesTheSameKeysEveryTime() {
        #expect(SigningKey(testSeed: "alice").rawRepresentation == SigningKey(testSeed: "alice").rawRepresentation)
        #expect(
            PrivateAgreementKey(testSeed: "alice").rawRepresentation
                == PrivateAgreementKey(testSeed: "alice").rawRepresentation
        )
        #expect(SecretKey(testSeed: "alice").rawRepresentation == SecretKey(testSeed: "alice").rawRepresentation)
        #expect(Identity(testSeed: "alice").fingerprint == Identity(testSeed: "alice").fingerprint)
        #expect(PrivateKey(testSeed: "alice").rawRepresentation == PrivateKey(testSeed: "alice").rawRepresentation)
    }

    @Test func theKeysDontChangeFromOneVersionToTheNext() {
        // HKDF-SHA256 of the seed, salt "test seed" and the kind of key as info.
        #expect(
            SigningKey(testSeed: "alice").rawRepresentation.hex
                == "f81027dd0d8fadf7b5a63505d6b769e092219d86393d4e7ce973abf0218b7b99"
        )
        #expect(
            PrivateAgreementKey(testSeed: "alice").rawRepresentation.hex
                == "963e3598d08d1851ba54abcc0b15ef59b20dcf4309b6978e02a0b49fbd28163b"
        )
        // X25519 of those bytes and the base point, as RFC 7748 works it out.
        #expect(
            PrivateAgreementKey(testSeed: "alice").publicKey.rawRepresentation.hex
                == "ad2162087f052f2c73d92d1ce983eda85ab7e0ddfb6d45c2425be9d22839a85f"
        )
        #expect(
            SecretKey(testSeed: "alice").rawRepresentation.hex
                == "8f1b3beace410d01c036b9b94a89769313856d70087a5eb30c5e611c631f06ce"
        )
        #expect(
            PrivateKey(testSeed: "alice").rawRepresentation.hex
                == "8e90b3f88a1637b04271b6f464e128852aaac5676417cf53a6351016239ab2e6"
        )
        #expect(
            PrivateKey(testSeed: "alice").publicKey.hexEncodedString()
                == "89204eba7be17b1415d13b3a7b6718a2b356d0fea7fd139d1acd46e888f69601"
        )
    }

    @Test func differentSeedsGiveDifferentIdentities() {
        let alice = Identity(testSeed: "alice")
        let bob = Identity(testSeed: "bob")
        #expect(alice.publicIdentity != bob.publicIdentity)
        #expect(alice.fingerprint != bob.fingerprint)
    }

    @Test func oneSeedGivesUnrelatedKeysOfEachKind() {
        let signing = SigningKey(testSeed: "alice").rawRepresentation
        let agreement = PrivateAgreementKey(testSeed: "alice").rawRepresentation
        let secret = SecretKey(testSeed: "alice").rawRepresentation
        let nostr = PrivateKey(testSeed: "alice").rawRepresentation
        #expect(Set([signing, agreement, secret, nostr]).count == 4)
    }

    @Test func seededNostrKeysSignAndAgreeLikeRandomOnes() throws {
        let alice = PrivateKey(testSeed: "alice")
        let bob = PrivateKey(testSeed: "bob")
        #expect(alice.publicKey != bob.publicKey)

        let note = try UnsignedEvent(author: alice.publicKey, kind: .textNote, content: "hello", createdAt: .now)
            .signed(with: alice)
        #expect(note.author == alice.publicKey)

        let payload = try ConversationKey(privateKey: alice, publicKey: bob.publicKey).seal("hello")
        #expect(try ConversationKey(privateKey: bob, publicKey: alice.publicKey).open(payload) == "hello")
    }

    @Test func anEmptySeedStillMakesKeys() {
        #expect(SigningKey(testSeed: "").rawRepresentation.count == 32)
        #expect(SigningKey(testSeed: "").rawRepresentation != SigningKey(testSeed: " ").rawRepresentation)
    }

    @Test func anIdentityIsMadeOfTheKeysFromTheSameSeed() {
        let identity = Identity(testSeed: "carol")
        #expect(identity.signingKey.rawRepresentation == SigningKey(testSeed: "carol").rawRepresentation)
        #expect(identity.agreementKey.rawRepresentation == PrivateAgreementKey(testSeed: "carol").rawRepresentation)
    }

    @Test func seededIdentitiesSealSignAndOpenLikeRandomOnes() throws {
        let alice = Identity(testSeed: "alice")
        let bob = Identity(testSeed: "bob")
        let message = Data("hello".utf8)

        let sealed = try alice.seal(message, to: bob.publicIdentity)
        let (opened, sender) = try bob.open(sealed)
        #expect(opened == message)
        #expect(sender == alice.publicIdentity)

        let signature = try alice.signingKey.signature(for: message)
        #expect(alice.publicIdentity.verifyingKey.isValidSignature(signature, for: message))
        #expect(!bob.publicIdentity.verifyingKey.isValidSignature(signature, for: message))
    }

    @Test func aSeededSecretKeyStillSealsWithAFreshNonce() throws {
        let key = SecretKey(testSeed: "shared")
        let message = Data("hello".utf8)
        let first = try key.seal(message)
        let second = try key.seal(message)
        #expect(first != second)
        #expect(try SecretKey(testSeed: "shared").open(first) == message)
    }
}
