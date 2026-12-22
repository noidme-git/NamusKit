import Foundation
import NamusKitContacts
import NamusKitIdentity
import Testing

@Suite("One rule for what to call a person")
struct PersonNameTests {
    let identity = Identity()
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("A contact is called by their contact's name, and claims nothing apart")
    func contact() {
        var contact = Contact(
            publicIdentity: identity.publicIdentity,
            profile: Profile(name: "Ada"),
            nickname: "Mum",
            dateAdded: date
        )
        #expect(PersonName(contact).name == "Mum")
        #expect(PersonName(contact).claimedName == nil)
        contact.nickname = nil
        #expect(PersonName(contact).name == "Ada")
        contact.profile.name = nil
        #expect(PersonName(contact).name == identity.fingerprint.formatted(.short))
        #expect(PersonName(contact).claimedName == nil)
    }

    @Test("Anyone else is called by the start of their fingerprint, with the name they gave kept apart")
    func stranger() {
        let person = PersonName(stranger: identity.fingerprint, claimedName: "Ada")

        #expect(person.name == identity.fingerprint.formatted(.short))
        #expect(person.claimedName == "Ada")
        #expect(PersonName(stranger: identity.fingerprint).claimedName == nil)
    }

    /// Someone who calls themselves what the person calls a contact still shows by their own fingerprint, so they
    /// can't pass for the contact.
    @Test("A stranger who gives a contact's name is still called by their fingerprint")
    func strangerWithAContactsName() {
        let mum = Contact(publicIdentity: Identity().publicIdentity, nickname: "Mum", dateAdded: date)

        let stranger = PersonName(stranger: identity.fingerprint, claimedName: "Mum")

        #expect(stranger.name != PersonName(mum).name)
        #expect(stranger.claimedName == "Mum")
    }

    @Test(
        "A claimed name is cleaned as every name is, and one left empty is none",
        arguments: [
            ("  Bank\u{202E} Support \n", "Bank Support" as String?),
            ("\u{200B}\u{2060}", nil),
            ("", nil)
        ]
    )
    func claimedNameIsCleaned(_ given: String, _ kept: String?) {
        #expect(PersonName(stranger: identity.fingerprint, claimedName: given).claimedName == kept)
    }
}
