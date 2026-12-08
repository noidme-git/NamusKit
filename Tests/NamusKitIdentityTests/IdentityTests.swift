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

    @Test("Its descriptions and dump show neither private key")
    func descriptionsHideThePrivateKeys() throws {
        let identity = try knownIdentity()
        expectRedacted(identity, hiding: try Data(hex: Vectors.rfc8032Test1.seed))
        expectRedacted(identity, hiding: try Data(hex: Vectors.alicePrivateKey))
    }
}
