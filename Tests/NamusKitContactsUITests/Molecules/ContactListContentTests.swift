import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitUI
import Testing
@testable import NamusKitContactsUI

@Suite("What a contact list shows")
struct ContactListContentTests {
    let policy = ContactListPolicy(locale: Locale(identifier: "en_US"))
    let ada = makeContact(Cast.ada, name: "Anya Lal")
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

    /// The content of `snapshot`, with `blocked` blocked in the app's block list.
    func made(_ snapshot: ContactStore.Snapshot, blocking blocked: [Identity] = []) -> ContactListContent {
        var content = ContactListContent()
        _ = content.setSnapshot(snapshot)
        _ = content.setBlocks(blocks(blocked))
        return content
    }

    /// A block list that blocks `people`, a second apart, in that order.
    func blocks(_ people: [Identity]) -> BlockList.Snapshot {
        var items: [BlockList.Item: Date] = [:]
        for (index, person) in people.enumerated() {
            items[.person(PersonID(person.id))] = testStartDate + TimeInterval(index)
        }
        return BlockList.Snapshot(items: items, updatedDate: testStartDate + TimeInterval(people.count))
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
                request(.incoming, from: Cast.eve, name: "Anya Lal"),
                request(.incoming, from: Cast.cleo, name: "Cleo"),
                request(.outgoing, from: Cast.dev, name: "Anya Lal")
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
        let snapshot = ContactStore.Snapshot(contacts: [ada, bob])
        let hidden = display(made(snapshot, blocking: [Cast.bob]))
        #expect(hidden.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])
        #expect(hidden.blockedPeople.map(\.id) == [Cast.bob.id])
        #expect(hidden.blockedPeople[0].name == "Bob")
        #expect(hidden.blockedPeople[0].isBlocked)
        #expect(hidden.contactCount == 1)

        var keeping = policy
        keeping.showsBlockedContacts = true
        let kept = display(made(snapshot, blocking: [Cast.bob]), policy: keeping)
        #expect(kept.sections.flatMap(\.people).map(\.id).contains(Cast.bob.id))
        #expect(kept.sections.flatMap(\.people).first { $0.id == Cast.bob.id }?.isBlocked == true)
        #expect(kept.contactCount == 2)
    }

    @Test("Blocked strangers show by their fingerprints, in the order they were blocked")
    func blockedStrangers() {
        let content = made(ContactStore.Snapshot(contacts: [ada]), blocking: [Cast.eve, Cast.ada])
        let blocked = display(content).blockedPeople
        #expect(blocked.map(\.id) == [Cast.eve.id, Cast.ada.id])
        #expect(blocked[0].name == Cast.eve.id.formatted(.short))
        #expect(blocked[0].relationship == .stranger)
        #expect(blocked[1].relationship == .contact)
    }

    @Test("Of the app's block list, only the people a fingerprint names show: never its words, topics or subjects")
    func blocksOfOtherKinds() throws {
        var blocks = blocks([Cast.eve])
        blocks.items[.word("lal")] = testStartDate
        blocks.items[.topic("lal")] = testStartDate
        blocks.items[.subject(try #require(ContentID(rawValue: "listing-7")))] = testStartDate
        blocks.items[.person(try #require(PersonID(rawValue: "account-7")))] = testStartDate
        var content = made(ContactStore.Snapshot(contacts: [ada]))

        let changed = content.setBlocks(blocks)
        #expect(changed)
        let shown = display(content)
        #expect(shown.blockedPeople.map(\.id) == [Cast.eve.id])
        #expect(shown.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])
        let changedAgain = content.setBlocks(blocks)
        #expect(changedAgain == false)
    }

    @Test("A search keeps only the people whose names hold it, in every list, and the count stays")
    func search() {
        let snapshot = ContactStore.Snapshot(
            contacts: [ada, bob],
            requests: [
                request(.incoming, from: Cast.cleo, name: "Cleo"),
                request(.outgoing, from: Cast.dev, name: "Mrs Lal")
            ]
        )
        // Letters no fingerprint has, so a blocked stranger's digits can't match.
        let shown = display(made(snapshot, blocking: [Cast.eve]), search: " lal ")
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
        #expect(notice == SafetyNotice(reason: .keysChanged, contactID: Cast.ada.id, contactName: "Anya Lal"))
        #expect(people.first { $0.id == Cast.bob.id }?.notice == nil)
    }

    @Test("A new order sorts the contacts again, as new contacts do; a search keeps the order there is")
    func orderFollowsPolicyAndContacts() {
        let zoya = makeContact(Cast.cleo, name: "Zoya", dateAdded: testStartDate + 60)
        var content = made(ContactStore.Snapshot(contacts: [ada, zoya, bob]))
        func names(_ policy: ContactListPolicy, search: String = "") -> [String] {
            content.shown(policy: policy, searchText: search, image: { _ in nil }, hasNewKeys: { _ in false })
                .sections.flatMap(\.people).map(\.name)
        }
        var newest = policy
        newest.sorting = .recentlyAdded
        newest.grouping = .ungrouped
        #expect(names(policy) == ["Anya Lal", "Bob", "Zoya"])
        #expect(names(newest).first == "Zoya")
        #expect(names(policy, search: "y") == ["Anya Lal", "Zoya"])

        let anna = makeContact(Cast.dev, name: "Anna")
        _ = content.setSnapshot(ContactStore.Snapshot(contacts: [ada, zoya, bob, anna]))
        #expect(names(policy) == ["Anna", "Anya Lal", "Bob", "Zoya"])
    }
}
