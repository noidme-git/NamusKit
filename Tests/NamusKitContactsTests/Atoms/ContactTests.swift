import Foundation
import NamusKitContacts
import NamusKitIdentity
import Testing

struct ContactTests {
    let identity = Identity()
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("A contact's ID is its public identity's fingerprint")
    func idIsTheFingerprint() {
        let contact = Contact(publicIdentity: identity.publicIdentity, dateAdded: date)
        #expect(contact.id == identity.fingerprint)
    }

    @Test("The display name is the nickname, then their own name, then the start of the fingerprint")
    func displayNamePrecedence() {
        var contact = Contact(
            publicIdentity: identity.publicIdentity,
            profile: Profile(name: "Ada"),
            nickname: "Mum",
            dateAdded: date
        )
        #expect(contact.displayName == "Mum")
        contact.nickname = nil
        #expect(contact.displayName == "Ada")
        contact.profile.name = nil
        #expect(contact.displayName == identity.fingerprint.formatted(.short))
    }

    @Test("A nickname is cleaned like a profile name, whenever it's set")
    func nicknamesAreCleaned() {
        var contact = Contact(publicIdentity: identity.publicIdentity, nickname: "  Mum\u{202E} ", dateAdded: date)
        #expect(contact.nickname == "Mum")
        contact.nickname = "\u{200B}"
        #expect(contact.nickname == nil)
    }

    @Test("A new contact isn't verified unless you say so")
    func notVerifiedByDefault() {
        #expect(Contact(publicIdentity: identity.publicIdentity, dateAdded: date).isVerified == false)
        #expect(Contact(publicIdentity: identity.publicIdentity, isVerified: true, dateAdded: date).isVerified)
    }

    @Test("Contacts with the same keys and details are equal")
    func equality() {
        let first = Contact(publicIdentity: identity.publicIdentity, profile: Profile(name: "Ada"), dateAdded: date)
        let second = Contact(publicIdentity: identity.publicIdentity, profile: Profile(name: "Ada"), dateAdded: date)
        #expect(first == second)
        let someoneElse = Contact(
            publicIdentity: Identity().publicIdentity,
            profile: Profile(name: "Ada"),
            dateAdded: date
        )
        #expect(first != someoneElse)
    }
}
