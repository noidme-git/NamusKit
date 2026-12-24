import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitChatMessaging

/// The inbox's directory over NamusKitContacts: one rule names everyone, the app's marks show after a name, and a
/// group is known by its other members.
struct ContactsInboxDirectoryTests {
    /// `identity` as a contact named `nickname`.
    func contact(_ identity: Identity, nickname: String, isVerified: Bool = false) -> Contact {
        Contact(
            publicIdentity: identity.publicIdentity,
            nickname: nickname,
            isVerified: isVerified,
            dateAdded: startDate
        )
    }

    @Test("A contact is named by their contact's name, is in the contacts filter, and claims no name")
    func contactNamedByContact() {
        let directory = ContactsInboxDirectory(ContactStore.Snapshot(contacts: [contact(Cast.zebra, nickname: "Zed")]))
        let person = directory.person(Cast.person(Cast.zebra))
        #expect(person.name == "Zed")
        #expect(person.isContact)
        #expect(person.claimedName == nil)
        #expect(person.isBlocked == false)
    }

    @Test("Anyone else is named by the start of their fingerprint, with the name they gave kept apart")
    func strangerByOneRule() {
        let request = ContactRequest(
            direction: .incoming,
            publicIdentity: Cast.yak.publicIdentity,
            profile: Profile(name: "Mum"),
            date: startDate
        )
        let directory = ContactsInboxDirectory(ContactStore.Snapshot(requests: [request]))
        let person = directory.person(Cast.person(Cast.yak))
        #expect(person.name == PersonName(stranger: Cast.yak.fingerprint).name)
        #expect(person.name != "Mum")
        #expect(person.claimedName == "Mum")
        #expect(person.isContact == false)
        #expect(directory.person(Cast.person(Cast.xerus)).claimedName == nil)
    }

    @Test("Someone the app's block list blocks is marked blocked, contact or not; its other kinds block nobody")
    func blockedPeople() throws {
        let blocks = BlockList.Snapshot(
            items: [
                .person(Cast.person(Cast.zebra)): startDate,
                .person(Cast.person(Cast.yak)): startDate,
                .word(PersonID(Cast.xerus.fingerprint).rawValue): startDate,
                .subject(try #require(ContentID(rawValue: PersonID(Cast.xerus.fingerprint).rawValue))): startDate
            ],
            updatedDate: startDate
        )
        let directory = ContactsInboxDirectory(
            ContactStore.Snapshot(contacts: [contact(Cast.zebra, nickname: "Zed")]),
            blocks: blocks
        )
        #expect(directory.person(Cast.person(Cast.zebra)).isBlocked)
        #expect(directory.person(Cast.person(Cast.yak)).isBlocked)
        #expect(directory.person(Cast.person(Cast.xerus)).isBlocked == false)
        #expect(directory.blockedCount == 2)
    }

    @Test("What the app checked about a contact, and its one status, show after their name")
    func verificationsAndHighlight() {
        let marks = ContactsInboxDirectory.Marks(
            verifications: { $0.isVerified ? [.phone] : [] },
            highlight: { $0 == Cast.person(Cast.yak) ? Highlight(Text(verbatim: "Top")) : nil },
            subject: { _, _ in nil }
        )
        let directory = ContactsInboxDirectory(
            ContactStore.Snapshot(contacts: [contact(Cast.zebra, nickname: "Zed", isVerified: true)]),
            marks: marks
        )
        #expect(directory.person(Cast.person(Cast.zebra)).verifications == [.phone])
        #expect(directory.person(Cast.person(Cast.zebra)).highlight == nil)
        #expect(directory.person(Cast.person(Cast.yak)).verifications == [])
        #expect(directory.person(Cast.person(Cast.yak)).highlight == Highlight(Text(verbatim: "Top")))
    }

    @Test("A group is known by its other members; a conversation that isn't a known group has none")
    func groupsByMembers() throws {
        let team = try #require(ConversationRecord.ID(rawValue: "group:team"))
        let directory = ContactsInboxDirectory(groups: [team: [Cast.person(Cast.zebra), Cast.person(Cast.yak)]])
        #expect(directory.group(team) == InboxGroup(members: [Cast.person(Cast.zebra), Cast.person(Cast.yak)]))
        let other = try #require(ConversationRecord.ID(rawValue: "group:other"))
        #expect(directory.group(other) == nil)
    }
}
