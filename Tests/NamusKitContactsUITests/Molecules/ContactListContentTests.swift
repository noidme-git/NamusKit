import Foundation
import NamusKitContacts
import NamusKitIdentity
import NamusKitUI
import Testing
@testable import NamusKitContactsUI

@Suite("What a contact list shows")
struct ContactListContentTests {
    let policy = ContactListPolicy(locale: Locale(identifier: "en_US"))
    let ada = makeContact(Cast.ada, name: "Ada Lovelace")
    let bob = makeContact(Cast.bob, name: "Bob")

    func request(
        _ direction: ContactRequest.Direction,
        from identity: Identity,
        name: String?
    ) -> ContactRequest {
        ContactRequest(
            direction: direction,
            publicIdentity: identity.publicIdentity,
            profile: Profile(name: name),
            date: testStartDate
        )
    }

    func made(_ snapshot: ContactStore.Snapshot) -> ContactListContent {
        var content = ContactListContent()
        _ = content.setSnapshot(snapshot)
        return content
    }

    func display(
        _ content: ContactListContent,
        policy: ContactListPolicy? = nil,
        search: String = "",
        image: (Fingerprint) -> ImageReference? = { _ in nil },
        newKeys: Set<Fingerprint> = []
    ) -> ContactListContent.Shown {
        var content = content
        return content.shown(
            policy: policy ?? self.policy,
            searchText: search,
            image: image,
            hasNewKeys: { newKeys.contains($0) }
        )
    }

    @Test("The contacts show in sections, whose titles make the index")
    func sections() {
        let shown = display(made(ContactStore.Snapshot(contacts: [bob, ada])))
        #expect(shown.sections.map(\.title) == ["A", "B"])
        #expect(shown.contactCount == 2)
    }

    @Test("An ungrouped list has one section with an empty title")
    func ungrouped() {
        var ungrouped = policy
        ungrouped.grouping = .ungrouped
        let shown = display(made(ContactStore.Snapshot(contacts: [bob, ada])), policy: ungrouped)
        #expect(shown.sections.map(\.title) == [""])
    }

    @Test("A request received from someone with a contact's name carries a notice; one sent never does")
    func requestNotices() {
        let snapshot = ContactStore.Snapshot(
            contacts: [ada],
            requests: [
                request(.incoming, from: Cast.eve, name: "Ada Lovelace"),
                request(.incoming, from: Cast.cleo, name: "Cleo"),
                request(.outgoing, from: Cast.dev, name: "Ada Lovelace")
            ]
        )
        let shown = display(made(snapshot))
        #expect(shown.receivedRequests.map(\.id) == [Cast.eve.id, Cast.cleo.id])
        #expect(shown.receivedRequests[0].notice?.reason == .looksLikeContact)
        #expect(shown.receivedRequests[0].notice?.contactID == Cast.ada.id)
        #expect(shown.receivedRequests[1].notice == nil)
        #expect(shown.sentRequests.map(\.id) == [Cast.dev.id])
        #expect(shown.sentRequests[0].notice == nil)
        #expect(shown.sentRequests[0].relationship == .requestSent)
    }

    @Test("A blocked contact leaves the sections for the blocked, unless the policy keeps them")
    func blockedContacts() {
        let snapshot = ContactStore.Snapshot(contacts: [ada, bob], blockedIDs: [Cast.bob.id])
        let hidden = display(made(snapshot))
        #expect(hidden.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])
        #expect(hidden.blockedPeople.map(\.id) == [Cast.bob.id])
        #expect(hidden.blockedPeople[0].name == "Bob")
        #expect(hidden.blockedPeople[0].isBlocked)
        #expect(hidden.contactCount == 1)

        var keeping = policy
        keeping.showsBlockedContacts = true
        let kept = display(made(snapshot), policy: keeping)
        #expect(kept.sections.flatMap(\.people).map(\.id).contains(Cast.bob.id))
        #expect(kept.sections.flatMap(\.people).first { $0.id == Cast.bob.id }?.isBlocked == true)
        #expect(kept.contactCount == 2)
    }

    @Test("Blocked strangers show by their fingerprints, in the order they were blocked")
    func blockedStrangers() {
        let snapshot = ContactStore.Snapshot(contacts: [ada], blockedIDs: [Cast.eve.id, Cast.ada.id])
        let blocked = display(made(snapshot)).blockedPeople
        #expect(blocked.map(\.id) == [Cast.eve.id, Cast.ada.id])
        #expect(blocked[0].name == Cast.eve.id.formatted(.short))
        #expect(blocked[0].relationship == .stranger)
        #expect(blocked[1].relationship == .contact)
    }

    @Test("A search keeps only the people whose names hold it, in every list, and the count stays")
    func search() {
        let snapshot = ContactStore.Snapshot(
            contacts: [ada, bob],
            requests: [
                request(.incoming, from: Cast.cleo, name: "Cleo"),
                request(.outgoing, from: Cast.dev, name: "Mrs Lovelace")
            ],
            blockedIDs: [Cast.eve.id]
        )
        // Letters no fingerprint has, so a blocked stranger's digits can't match.
        let shown = display(made(snapshot), search: " lovelace ")
        #expect(shown.sections.map(\.title) == ["A"])
        #expect(shown.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])
        #expect(shown.receivedRequests.isEmpty)
        #expect(shown.sentRequests.map(\.id) == [Cast.dev.id])
        #expect(shown.blockedPeople.isEmpty)
        #expect(shown.contactCount == 2)
    }

    @Test("A search that matches nobody shows no sections")
    func searchForNobody() {
        let shown = display(made(ContactStore.Snapshot(contacts: [ada, bob])), search: "zebra")
        #expect(shown.sections.isEmpty)
    }

    @Test("Presence shows where it's set, and hidden takes it away")
    func presence() {
        var content = made(
            ContactStore.Snapshot(contacts: [ada], requests: [request(.incoming, from: Cast.cleo, name: nil)])
        )
        let online = content.setPresence(.online, for: Cast.ada.id)
        let onlineAgain = content.setPresence(.online, for: Cast.ada.id)
        let composing = content.setPresence(.composing(.text), for: Cast.cleo.id)
        #expect(online)
        #expect(onlineAgain == false)
        #expect(composing)
        let shown = display(content)
        #expect(shown.sections[0].people[0].presence == .online)
        #expect(shown.receivedRequests[0].presence == .composing(.text))
        let hidden = content.setPresence(.hidden, for: Cast.ada.id)
        let hiddenAgain = content.setPresence(.hidden, for: Cast.ada.id)
        #expect(hidden)
        #expect(hiddenAgain == false)
        #expect(display(content).sections[0].people[0].presence == .hidden)
    }

    @Test("Each person's picture comes from the app")
    func pictures() {
        let shown = display(made(ContactStore.Snapshot(contacts: [ada]))) { id in
            ImageReference(id: "avatar-\(id.hexEncodedString())")
        }
        #expect(shown.sections[0].people[0].image?.id == "avatar-\(Cast.ada.id.hexEncodedString())")
    }

    @Test("The same snapshot again changes nothing; a new one does")
    func snapshotChanges() {
        var content = ContactListContent()
        let empty = content.setSnapshot(ContactStore.Snapshot())
        let first = content.setSnapshot(ContactStore.Snapshot(contacts: [ada]))
        let same = content.setSnapshot(ContactStore.Snapshot(contacts: [ada]))
        #expect(empty == false)
        #expect(first)
        #expect(same == false)
    }

    @Test("A renamed contact is compared by their new name")
    func lookalikesFollowRenames() {
        var content = made(
            ContactStore.Snapshot(contacts: [ada], requests: [request(.incoming, from: Cast.eve, name: "Mum")])
        )
        #expect(display(content).receivedRequests[0].notice == nil)
        var renamed = ada
        renamed.nickname = "Mum"
        _ = content.setSnapshot(
            ContactStore.Snapshot(contacts: [renamed], requests: [request(.incoming, from: Cast.eve, name: "Mum")])
        )
        #expect(display(content).receivedRequests[0].notice?.contactName == "Mum")
    }

    @Test("An unverified contact whose keys the app says changed carries a notice in their row; a verified one doesn't")
    func newKeys() {
        var verified = bob
        verified.isVerified = true
        let shown = display(made(ContactStore.Snapshot(contacts: [ada, verified])), newKeys: [Cast.ada.id, Cast.bob.id])
        let people = shown.sections.flatMap(\.people)
        let notice = people.first { $0.id == Cast.ada.id }?.notice
        #expect(notice == SafetyNotice(reason: .keysChanged, contactID: Cast.ada.id, contactName: "Ada Lovelace"))
        #expect(people.first { $0.id == Cast.bob.id }?.notice == nil)
    }

    @Test("A new order sorts the contacts again, as new contacts do; a search keeps the order there is")
    func orderFollowsPolicyAndContacts() {
        let zed = makeContact(Cast.cleo, name: "Zed", dateAdded: testStartDate + 60)
        var content = made(ContactStore.Snapshot(contacts: [ada, zed, bob]))
        func names(_ policy: ContactListPolicy, search: String = "") -> [String] {
            content.shown(policy: policy, searchText: search, image: { _ in nil }, hasNewKeys: { _ in false })
                .sections.flatMap(\.people).map(\.name)
        }
        var newest = policy
        newest.sorting = .recentlyAdded
        newest.grouping = .ungrouped
        #expect(names(policy) == ["Ada Lovelace", "Bob", "Zed"])
        #expect(names(newest).first == "Zed")
        #expect(names(policy, search: "e") == ["Ada Lovelace", "Zed"])

        let anna = makeContact(Cast.dev, name: "Anna")
        _ = content.setSnapshot(ContactStore.Snapshot(contacts: [ada, zed, bob, anna]))
        #expect(names(policy) == ["Ada Lovelace", "Anna", "Bob", "Zed"])
    }
}
