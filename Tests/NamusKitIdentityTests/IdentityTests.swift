import Foundation
import NamusKitIdentity
import Testing

struct IdentityTests {
    @Test("Its public identity holds the public halves of its keys", .tags(.knownAnswer))
    func publicIdentityHoldsPublicKeys() throws {
        let publicIdentity = try knownIdentity().publicIdentity
        let verifyingKey = try Data(hex: Vectors.rfc8032Test1.publicKey)
        let agreementKey = try Data(hex: Vectors.alicePublicKey)
        #expect(publicIdentity.verifyingKey.rawRepresentation == verifyingKey)
        #expect(publicIdentity.agreementKey.rawRepresentation == agreementKey)
    }

    @Test("Its fingerprint is its public identity's")
    func fingerprintIsThePublicIdentitys() throws {
        let identity = try knownIdentity()
        #expect(identity.fingerprint == identity.publicIdentity.fingerprint)
        #expect(identity.fingerprint.hexEncodedString() == Vectors.fingerprintWithAlice)
    }

    @Test("New identities differ")
    func newIdentitiesDiffer() {
        #expect(Identity().fingerprint != Identity().fingerprint)
    }

    @Test("Its keys sign for it and open what's sealed to it")
    func keysWorkTogether() throws {
        let identity = Identity()
        let message = Data("hello".utf8)
        let signature = try identity.signingKey.signature(for: message)
        #expect(identity.publicIdentity.verifyingKey.isValidSignature(signature, for: message))
        let sealed = try identity.publicIdentity.agreementKey.seal(message)
        #expect(try identity.agreementKey.open(sealed) == message)
    }

    // MARK: Shared keys

    @Test("Shared keys are HKDF over the agreed secret with both fingerprints in the direction of travel",
          .tags(.knownAnswer))
    func sharedKeysMatchKnownAnswers() throws {
        let alice = try knownIdentity()
        let bob = try secondKnownIdentity()
        let aliceKeys = try alice.sharedKeys(with: bob.publicIdentity, info: Data("chat".utf8))
        let bobKeys = try bob.sharedKeys(with: alice.publicIdentity, info: Data("chat".utf8))
        #expect(aliceKeys.sending.rawRepresentation == (try Data(hex: Vectors.sharedKeyToBob)))
        #expect(aliceKeys.receiving.rawRepresentation == (try Data(hex: Vectors.sharedKeyToAlice)))
        #expect(bobKeys.sending.rawRepresentation == aliceKeys.receiving.rawRepresentation)
        #expect(bobKeys.receiving.rawRepresentation == aliceKeys.sending.rawRepresentation)
    }

    @Test("What one side's sending key seals opens with the other's receiving key, and not when reflected")
    func sharedKeysHaveADirection() throws {
        let alice = Identity()
        let bob = Identity()
        let aliceKeys = try alice.sharedKeys(with: bob.publicIdentity, info: Data("chat".utf8))
        let bobKeys = try bob.sharedKeys(with: alice.publicIdentity, info: Data("chat".utf8))
        let message = Data("hello".utf8)
        let sealed = try aliceKeys.sending.seal(message)
        #expect(try bobKeys.receiving.open(sealed) == message)
        #expect(throws: IdentityError.authenticationFailed) {
            try aliceKeys.receiving.open(sealed)
        }
        #expect(throws: IdentityError.authenticationFailed) {
            try bobKeys.sending.open(sealed)
        }
    }

    @Test("A public identity that borrows someone's agreement key gets other keys than theirs")
    func sharedKeysAreBoundToBothIdentities() throws {
        let alice = Identity()
        let bob = Identity()
        let mallory = PublicIdentity(
            verifyingKey: SigningKey().verifyingKey,
            agreementKey: bob.publicIdentity.agreementKey
        )
        let withBob = try alice.sharedKeys(with: bob.publicIdentity, info: Data("chat".utf8))
        let withMallory = try alice.sharedKeys(with: mallory, info: Data("chat".utf8))
        #expect(withBob.sending.rawRepresentation != withMallory.sending.rawRepresentation)
        #expect(withBob.receiving.rawRepresentation != withMallory.receiving.rawRepresentation)
    }

    @Test("Different info gives different shared keys")
    func sharedKeysSeparatePurposes() throws {
        let alice = Identity()
        let bob = Identity().publicIdentity
        let chat = try alice.sharedKeys(with: bob, info: Data("chat".utf8))
        let calls = try alice.sharedKeys(with: bob, info: Data("calls".utf8))
        #expect(chat.sending.rawRepresentation != calls.sending.rawRepresentation)
        #expect(chat.receiving.rawRepresentation != calls.receiving.rawRepresentation)
    }

    @Test("Its descriptions and dump show neither private key")
    func descriptionsHideThePrivateKeys() throws {
        let identity = try knownIdentity()
        expectRedacted(identity, hiding: try Data(hex: Vectors.rfc8032Test1.seed))
        expectRedacted(identity, hiding: try Data(hex: Vectors.alicePrivateKey))
    }
}
