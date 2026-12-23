import Foundation
import NamusKitIdentity
import Testing

/// The stored form of each key type: what ``KeyRing`` writes after the format byte, and reads back.
struct StoredKeyTests {
    /// What an identity store wrote for RFC 8032 test 1's seed and RFC 7748's Alice before keys had a stored form of
    /// their own: the format byte 1, the seed, then the agreement key.
    static let pinnedIdentityRecord = """
        01\
        9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60\
        77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a
        """

    // MARK: Identity

    @Test("An identity stored before keys had a stored form opens with the same keys", .tags(.knownAnswer))
    func pinnedIdentityRecordOpens() throws {
        let record = try Data(hex: Self.pinnedIdentityRecord)
        #expect(record.first == Identity.storedFormat)
        let identity = try Identity(storedBytes: record.dropFirst())
        expectSameKeys(identity, try knownIdentity())
    }

    @Test("An identity's stored form is its seed, then its agreement key, after format 1", .tags(.knownAnswer))
    func identityStoredFormIsUnchanged() throws {
        let record = try Data(hex: Self.pinnedIdentityRecord)
        #expect(Identity.storedFormat == 1)
        #expect(try knownIdentity().storedBytes == record.dropFirst())
    }

    @Test("A generated identity opens from its stored form with the same keys")
    func identityRoundTrips() throws {
        let identity = try Identity.generate()
        expectSameKeys(try Identity(storedBytes: identity.storedBytes), identity)
    }

    @Test("Two generated identities differ")
    func generatedIdentitiesDiffer() throws {
        #expect(try Identity.generate().fingerprint != Identity.generate().fingerprint)
    }

    @Test("An identity's stored form of the wrong length doesn't open", arguments: [0, 63, 65])
    func identityOfTheWrongLengthDoesNotOpen(byteCount: Int) {
        #expect(throws: IdentityError.malformedStoredData) {
            try Identity(storedBytes: Data(repeating: 7, count: byteCount))
        }
    }

    // MARK: Signing key

    @Test("A signing key's stored form is its 32-byte seed, after format 1", .tags(.knownAnswer))
    func signingKeyStoredFormIsItsSeed() throws {
        let seed = try Data(hex: Vectors.rfc8032Test1.seed)
        let signingKey = try SigningKey(rawRepresentation: seed)
        #expect(SigningKey.storedFormat == 1)
        #expect(signingKey.storedBytes == seed)
        let opened = try SigningKey(storedBytes: seed)
        #expect(opened.verifyingKey.rawRepresentation == (try Data(hex: Vectors.rfc8032Test1.publicKey)))
    }

    @Test("A generated signing key opens from its stored form with the same key")
    func signingKeyRoundTrips() throws {
        let signingKey = try SigningKey.generate()
        let opened = try SigningKey(storedBytes: signingKey.storedBytes)
        #expect(opened.verifyingKey == signingKey.verifyingKey)
    }

    @Test("A signing key's stored form of the wrong length doesn't open", arguments: [0, 31, 33, 64])
    func signingKeyOfTheWrongLengthDoesNotOpen(byteCount: Int) {
        #expect(throws: IdentityError.malformedStoredData) {
            try SigningKey(storedBytes: Data(repeating: 7, count: byteCount))
        }
    }
}
