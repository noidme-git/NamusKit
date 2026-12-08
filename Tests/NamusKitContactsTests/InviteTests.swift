import Foundation
@testable import NamusKitContacts
import NamusKitIdentity
import NamusKitWire
import Testing

struct InviteTests {
    let identity = Identity()
    let expiration = Date(timeIntervalSince1970: 1_800_000_600)

    @Test("An invite carries its maker's public identity, profile and expiration date")
    func carriesItsDetails() throws {
        let profile = Profile(name: "Ada", appData: Data([1, 2, 3]))
        let invite = try Invite(signedBy: identity, profile: profile, expirationDate: expiration)
        #expect(invite.publicIdentity == identity.publicIdentity)
        #expect(invite.profile == profile)
        #expect(invite.expirationDate == expiration)
    }

    @Test("An invite reads back the same from its bytes")
    func readsBack() throws {
        let profile = Profile(name: "Ada", appData: Data([9]))
        let invite = try Invite(signedBy: identity, profile: profile, expirationDate: expiration)
        #expect(try Invite.decode(invite.encoded) == invite)
    }

    @Test("Each invite gets its own ID, even with the same details")
    func idsAreUnique() throws {
        let first = try Invite(signedBy: identity, expirationDate: expiration)
        let second = try Invite(signedBy: identity, expirationDate: expiration)
        #expect(first.id != second.id)
    }

    @Test("The fraction of a second is dropped from the expiration date")
    func expirationIsWholeSeconds() throws {
        let invite = try Invite(signedBy: identity, expirationDate: expiration.addingTimeInterval(0.75))
        #expect(invite.expirationDate == expiration)
    }

    @Test("Making an invite refuses app data over the maximum, and takes the maximum")
    func appDataLimit() throws {
        let tooLong = Profile(appData: Data(count: Profile.maximumAppDataLength + 1))
        #expect(throws: ContactsError.appDataTooLong) {
            try Invite(signedBy: identity, profile: tooLong, expirationDate: expiration)
        }
        let longest = Profile(appData: Data(repeating: 7, count: Profile.maximumAppDataLength))
        let invite = try Invite(signedBy: identity, profile: longest, expirationDate: expiration)
        #expect(try Invite.decode(invite.encoded).profile == longest)
    }

    @Test("Changing any byte of an invite makes it fail to read")
    func everyByteIsCovered() throws {
        let invite = try Invite(signedBy: identity, profile: Profile(name: "Ada"), expirationDate: expiration)
        for index in invite.encoded.indices {
            var tampered = invite.encoded
            tampered[index] ^= 0x01
            do {
                let read = try Invite.decode(tampered)
                Issue.record("Byte \(index) changed, yet the invite read as \(read.id)")
            } catch {
                #expect([.malformedInvite, .authenticationFailed, .unsupportedVersion].contains(error))
            }
        }
    }

    @Test("An invite signed by one identity but naming another doesn't read")
    func signatureMustBeTheInvitersOwn() throws {
        let other = Identity()
        let records = [
            TLVRecord(tag: Invite.Field.id.rawValue, value: UUID().bytes),
            TLVRecord(tag: Invite.Field.publicIdentity.rawValue, value: other.publicIdentity.rawRepresentation),
            TLVRecord(tag: Invite.Field.expirationDate.rawValue, value: RecordValue.date(expiration))
        ]
        let forged = try Invite.format.encode(records, signedWith: identity.signingKey)
        #expect(throws: ContactsError.authenticationFailed) {
            try Invite.decode(forged)
        }
    }

    @Test("Fields a newer version adds are skipped, and still covered by the signature")
    func unknownFieldsAreSkipped() throws {
        let records = [
            TLVRecord(tag: Invite.Field.id.rawValue, value: UUID().bytes),
            TLVRecord(tag: Invite.Field.publicIdentity.rawValue, value: identity.publicIdentity.rawRepresentation),
            TLVRecord(tag: Invite.Field.expirationDate.rawValue, value: RecordValue.date(expiration)),
            TLVRecord(tag: Invite.Field.name.rawValue, value: Data("Ada".utf8)),
            TLVRecord(tag: 99, value: Data("from a newer version".utf8))
        ]
        let bytes = try Invite.format.encode(records, signedWith: identity.signingKey)
        let invite = try Invite.decode(bytes)
        #expect(invite.profile.name == "Ada")
        #expect(invite.encoded == bytes)
    }

    @Test("A field that appears twice makes an invite malformed")
    func repeatedFieldsAreRefused() throws {
        let records = [
            TLVRecord(tag: Invite.Field.id.rawValue, value: UUID().bytes),
            TLVRecord(tag: Invite.Field.publicIdentity.rawValue, value: identity.publicIdentity.rawRepresentation),
            TLVRecord(tag: Invite.Field.expirationDate.rawValue, value: RecordValue.date(expiration)),
            TLVRecord(tag: Invite.Field.name.rawValue, value: Data("Ada".utf8)),
            TLVRecord(tag: Invite.Field.name.rawValue, value: Data("Eve".utf8))
        ]
        let bytes = try Invite.format.encode(records, signedWith: identity.signingKey)
        #expect(throws: ContactsError.malformedInvite) {
            try Invite.decode(bytes)
        }
    }

    @Test("A missing field makes an invite malformed")
    func missingFieldsAreRefused() throws {
        let records = [
            TLVRecord(tag: Invite.Field.publicIdentity.rawValue, value: identity.publicIdentity.rawRepresentation),
            TLVRecord(tag: Invite.Field.expirationDate.rawValue, value: RecordValue.date(expiration))
        ]
        let bytes = try Invite.format.encode(records, signedWith: identity.signingKey)
        #expect(throws: ContactsError.malformedInvite) {
            try Invite.decode(bytes)
        }
    }

    @Test("A name in an invite is cleaned when it's read")
    func namesAreCleanedOnReading() throws {
        let records = [
            TLVRecord(tag: Invite.Field.id.rawValue, value: UUID().bytes),
            TLVRecord(tag: Invite.Field.publicIdentity.rawValue, value: identity.publicIdentity.rawRepresentation),
            TLVRecord(tag: Invite.Field.expirationDate.rawValue, value: RecordValue.date(expiration)),
            TLVRecord(tag: Invite.Field.name.rawValue, value: Data("\u{202E}Ada \n Lovelace".utf8))
        ]
        let bytes = try Invite.format.encode(records, signedWith: identity.signingKey)
        #expect(try Invite.decode(bytes).profile.name == "Ada Lovelace")
    }

    @Test("A name that isn't UTF-8 makes an invite malformed")
    func namesMustBeUTF8() throws {
        let records = [
            TLVRecord(tag: Invite.Field.id.rawValue, value: UUID().bytes),
            TLVRecord(tag: Invite.Field.publicIdentity.rawValue, value: identity.publicIdentity.rawRepresentation),
            TLVRecord(tag: Invite.Field.expirationDate.rawValue, value: RecordValue.date(expiration)),
            TLVRecord(tag: Invite.Field.name.rawValue, value: Data([0xFF, 0xFE]))
        ]
        let bytes = try Invite.format.encode(records, signedWith: identity.signingKey)
        #expect(throws: ContactsError.malformedInvite) {
            try Invite.decode(bytes)
        }
    }

    @Test("Another format version is reported as one, not as damage")
    func otherVersionsAreReported() throws {
        var bytes = try Invite(signedBy: identity, expirationDate: expiration).encoded
        bytes[bytes.startIndex] = 2
        #expect(throws: ContactsError.unsupportedVersion) {
            try Invite.decode(bytes)
        }
    }

    @Test("Bytes too short or too long for an invite are malformed")
    func lengthLimits() {
        #expect(throws: ContactsError.malformedInvite) { try Invite.decode(Data()) }
        #expect(throws: ContactsError.malformedInvite) { try Invite.decode(Data([1])) }
        let tooLong = Data(count: Invite.maximumEncodedLength + 1)
        #expect(throws: ContactsError.malformedInvite) { try Invite.decode(tooLong) }
    }
}
