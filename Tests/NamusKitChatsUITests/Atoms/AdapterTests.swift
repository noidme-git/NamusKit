import Foundation
import NamusKitContacts
import NamusKitGroups
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitChatsUI

/// The small adapters from Messaging, Contacts and Groups to what a row shows.
struct AdapterTests {
    let chat = Conversation(with: Cast.ana)

    // MARK: Delivery marks

    @Test(arguments: [
        (DeliveryState.queued, DeliveryStatus.pending),
        (.sending, .pending),
        (.accepted, .sent),
        (.delivered, .delivered),
        (.read, .read),
        (.failed(.expired), .failed),
        (.failed(.refused), .failed),
        (.failed(.evicted), .failed)
    ])
    func anOwnMessageShowsTheMarksOfItsState(state: DeliveryState, status: DeliveryStatus) {
        let message = Sample.outgoing("hi", in: chat.id, to: [Cast.ana], state: state, at: 0)
        #expect(DeliveryStatus(of: message) == status)
    }

    @Test func aGroupMessageShowsItsLeastAdvancedState() {
        var message = Sample.outgoing("hi", in: .group("g"), to: [Cast.ana, Cast.ben], state: .read, at: 0)
        message.deliveryStates[Cast.ben.fingerprint] = .accepted
        #expect(DeliveryStatus(of: message) == .sent)
    }

    @Test func othersMessagesDeletedOnesAndThoseToNoOneShowNoMarks() {
        #expect(DeliveryStatus(of: Sample.incoming("hi", in: chat.id, from: Cast.ana, at: 0)) == nil)
        #expect(DeliveryStatus(of: Sample.outgoing("", in: chat.id, to: [Cast.ana], at: 0, isDeleted: true)) == nil)
        #expect(DeliveryStatus(of: Sample.outgoing("hi", in: .group("g"), to: [], at: 0)) == nil)
    }

    // MARK: People

    func snapshot(
        contacts: [Contact] = [],
        requests: [ContactRequest] = [],
        blocked: [PublicIdentity] = []
    ) -> ContactStore.Snapshot {
        ContactStore.Snapshot(contacts: contacts, requests: requests, blockedIDs: blocked.map(\.fingerprint))
    }

    func request(from person: PublicIdentity, named name: String?) -> ContactRequest {
        ContactRequest(direction: .incoming, publicIdentity: person, profile: Profile(name: name), date: testStart)
    }

    @Test func peopleKnowContactsByTheirNicknameOrName() {
        let people = People(snapshot(contacts: [
            Contact(publicIdentity: Cast.ana, profile: Profile(name: "Ana"), nickname: "Mum", dateAdded: testStart),
            Contact(publicIdentity: Cast.ben, profile: Profile(name: "Ben"), dateAdded: testStart)
        ]))
        #expect(people.name(of: .direct(Cast.ana.fingerprint)) == "Mum")
        #expect(people.name(of: .direct(Cast.ben.fingerprint)) == "Ben")
        #expect(people.contacts == [.direct(Cast.ana.fingerprint), .direct(Cast.ben.fingerprint)])
        #expect(people.name(of: .direct(Cast.cleo.fingerprint)) == nil)
    }

    @Test func aNameInARequestIsOnlyClaimedAndNamesNoOne() {
        let people = People(snapshot(
            requests: [
                request(from: Cast.cleo, named: "Mum"),
                request(from: Cast.dev, named: nil)
            ],
            blocked: [Cast.eve]
        ))
        #expect(people.name(of: .direct(Cast.cleo.fingerprint)) == nil)
        #expect(people.claimedName(of: .direct(Cast.cleo.fingerprint)) == "Mum")
        #expect(people.claimedName(of: .direct(Cast.dev.fingerprint)) == nil)
        #expect(people.isBlocked(.direct(Cast.eve.fingerprint)))
        #expect(!people.isBlocked(.direct(Cast.cleo.fingerprint)))
        #expect(people.contacts.isEmpty)
    }

    @Test func aContactsNameWinsAndTheirRequestClaimsNothing() {
        let people = People(snapshot(
            contacts: [Contact(publicIdentity: Cast.ana, profile: Profile(name: "Ana"), dateAdded: testStart)],
            requests: [request(from: Cast.ana, named: "Old")]
        ))
        #expect(people.name(of: .direct(Cast.ana.fingerprint)) == "Ana")
        #expect(people.claimedName(of: .direct(Cast.ana.fingerprint)) == nil)
    }

    @Test func someoneWhoCallsThemselvesAContactsNameIsTitledByTheirFingerprint() {
        let people = People(snapshot(
            contacts: [Contact(publicIdentity: Cast.ana, profile: Profile(name: "Mum"), dateAdded: testStart)],
            requests: [request(from: Cast.cleo, named: "Mum")]
        ))
        let title = ConversationTitle.title(of: Conversation(with: Cast.cleo), people: people, group: nil)
        #expect(title == Cast.cleo.fingerprint.formatted(.short))
    }

    // MARK: Titles

    var people: People {
        People(snapshot(contacts: [
            Contact(publicIdentity: Cast.ana, profile: Profile(name: "Ana"), dateAdded: testStart),
            Contact(publicIdentity: Cast.ben, profile: Profile(name: "Ben"), dateAdded: testStart)
        ]))
    }

    @Test func aConversationWithOnePersonIsCalledByItsTitleElseTheirName() {
        #expect(ConversationTitle.title(of: Conversation(with: Cast.ana), people: people, group: nil) == "Ana")
        let titled = Conversation(with: Cast.ana, title: "Mum's phone")
        #expect(ConversationTitle.title(of: titled, people: people, group: nil) == "Mum's phone")
        let blankTitle = Conversation(with: Cast.ana, title: "  ")
        #expect(ConversationTitle.title(of: blankTitle, people: people, group: nil) == "Ana")
    }

    @Test func someoneUnknownIsCalledByTheStartOfTheirFingerprint() {
        let stranger = Conversation(with: Cast.cleo)
        let title = ConversationTitle.title(of: stranger, people: people, group: nil)
        #expect(title == Cast.cleo.fingerprint.formatted(.short))
    }

    @Test func aGroupIsCalledByItsGroupNameThenItsTitleThenItsMembers() throws {
        let id = try GroupID(rawRepresentation: Data(repeating: 7, count: 32))
        let named = GroupState(id: id, name: "Climbing", members: [], creator: Cast.user.publicIdentity.fingerprint)
        let unnamed = GroupState(id: id, name: "", members: [], creator: Cast.user.publicIdentity.fingerprint)
        let titled = Conversation(group: id.description, participants: [Cast.ana, Cast.ben], title: "Old title")
        let untitled = Conversation(group: id.description, participants: [Cast.ana, Cast.ben])
        #expect(ConversationTitle.title(of: titled, people: people, group: named) == "Climbing")
        #expect(ConversationTitle.title(of: titled, people: people, group: unnamed) == "Old title")
        #expect(ConversationTitle.title(of: titled, people: people, group: nil) == "Old title")
        let members = ConversationTitle.title(of: untitled, people: people, group: nil)
        #expect(members == ["Ana", "Ben"].formatted(.list(type: .and)))
    }

    @Test func aGroupWithoutANameNamesOnlyItsFirstMembers() {
        let crowd = Conversation(group: "crowd", participants: [Cast.ana, Cast.ben, Cast.cleo, Cast.dev, Cast.eve])
        let title = ConversationTitle.title(of: crowd, people: people, group: nil)
        #expect(title.contains("Ana"))
        #expect(!title.contains(Cast.eve.fingerprint.formatted(.short)))
    }

    // MARK: Excerpts

    @Test func anExcerptIsOneTrimmedLine() {
        #expect(Excerpt.oneLine("  Hello\n\n  world \t ") == "Hello world")
        #expect(Excerpt.oneLine(" \n ") == nil)
        #expect(Excerpt.oneLine("") == nil)
    }

    @Test func anExcerptIsCutShortWithoutATrailingSpace() {
        let long = String(repeating: "a", count: Excerpt.maximumLength - 1) + " bcd"
        let line = Excerpt.oneLine(long)
        #expect(line == String(repeating: "a", count: Excerpt.maximumLength - 1))
        #expect(Excerpt.oneLine(String(repeating: "é", count: 500))?.count == Excerpt.maximumLength)
    }

    @Test func anExcerptKeepsWholeCharacters() {
        let family = "👩‍👩‍👧‍👦"
        let line = Excerpt.oneLine(String(repeating: family, count: 300))
        #expect(line?.count == Excerpt.maximumLength)
        #expect(line?.allSatisfy { String($0) == family } == true)
    }

    @Test func aLastItemShowsItsPreviewOnOneLine() {
        let message = Sample.outgoing("Hi\nthere", in: chat.id, to: [Cast.ana], state: .read, at: 30)
        let item = ThreadSummary.LastItem(message, preview: MessagePreview(message), author: nil)
        #expect(item == ThreadSummary.LastItem(
            kind: .text,
            excerpt: Text(verbatim: "Hi there"),
            date: testStart.addingTimeInterval(30),
            status: .read
        ))
    }

    // MARK: Small values

    @Test func folderNamesAreCleanedAndCut() {
        #expect(InboxFolder.cleanedName("  Close \n friends ") == "Close friends")
        #expect(InboxFolder.cleanedName(" \t ") == nil)
        #expect(InboxFolder.cleanedName(String(repeating: "x", count: 99))?.count == InboxFolder.maximumNameLength)
    }

    @Test func aPolicyKeepsItsNumbersSensible() {
        let policy = InboxPolicy(maximumPinnedCount: -1, searchDelay: .seconds(-2), maximumMessageResults: -5)
        #expect(policy.maximumPinnedCount == 0)
        #expect(policy.searchDelay == .zero)
        #expect(policy.maximumMessageResults == 0)
        #expect(InboxPolicy() == InboxPolicy(maximumPinnedCount: 3, hidesBlockedPeople: true))
    }

    @Test func aPolicyKeepsItsNumbersSensibleWhenTheyreSetLater() {
        var policy = InboxPolicy()
        policy.maximumPinnedCount = -1
        policy.searchDelay = .seconds(-2)
        policy.maximumMessageResults = -5
        #expect(policy.maximumPinnedCount == 0)
        #expect(policy.searchDelay == .zero)
        #expect(policy.maximumMessageResults == 0)
        policy.maximumPinnedCount = 5
        #expect(policy.maximumPinnedCount == 5)
    }

    @Test func aRowIsUnreadWithMessagesOrAMark() {
        let id = chat.id
        #expect(!InboxRow(id: id, summary: ThreadSummary(id: id.description, title: "A")).isUnread)
        #expect(InboxRow(id: id, summary: ThreadSummary(id: id.description, title: "A", unreadCount: 2)).isUnread)
        #expect(InboxRow(id: id, summary: ThreadSummary(id: id.description, title: "A", isMarkedUnread: true)).isUnread)
        #expect(InboxRow(id: .group("g"), summary: ThreadSummary(id: "group:g", title: "G")).isGroup)
    }
}
