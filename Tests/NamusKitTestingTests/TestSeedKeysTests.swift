import Foundation
import NamusKitIdentity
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
    }

    @Test func theKeysDontChangeFromOneVersionToTheNext() {
        // HKDF-SHA256 of the seed, salt "test seed" and the kind of key as info.
        #expect(
            SigningKey(testSeed: "alice").rawRepresentation.hex
                == "f81027dd0d8fadf7b5a63505d6b769e092219d86393d4e7ce973abf0218b7b99"
        )
        #expect(
            SecretKey(testSeed: "alice").rawRepresentation.hex
                == "8f1b3beace410d01c036b9b94a89769313856d70087a5eb30c5e611c631f06ce"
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
        #expect(Set([signing, agreement, secret]).count == 3)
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
