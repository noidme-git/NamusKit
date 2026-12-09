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

/// How an inbox's rows are made from the store's list, the contacts, the groups and the person's preferences.
struct InboxContentTests {
    let anaChat = Conversation(with: Cast.ana)
    let benChat = Conversation(with: Cast.ben)
    let cleoChat = Conversation(with: Cast.cleo)
    let team = Conversation(group: "team", participants: [Cast.ana, Cast.ben])

    var people: People {
        People(ContactStore.Snapshot(contacts: [
            Contact(publicIdentity: Cast.ana, profile: Profile(name: "Ana"), dateAdded: testStart),
            Contact(publicIdentity: Cast.ben, profile: Profile(name: "Ben"), dateAdded: testStart)
        ]))
    }

    /// How the tests make rows: the standard preview, no pictures, and groups by their identifiers' text.
    func making(
        preview: @escaping (Message) -> MessagePreview = MessagePreview.init,
        image: @escaping (Conversation.ID) -> ImageReference? = { _ in nil }
    ) -> InboxContent.Making {
        InboxContent.Making(preview: preview, image: image) { id in
            guard case .group(let key) = id else { return nil }
            return try? GroupID(hexEncoded: key)
        }
    }

    func rows(_ content: InboxContent, policy: InboxPolicy = InboxPolicy()) -> [InboxRow] {
        content.rows(policy: policy, making: making())
    }

    // MARK: Order

    @Test func pinnedRowsComeFirstTheLatestPinnedAtTheTopThenTheStoreOrder() {
        var content = InboxContent()
        content.summaries = [anaChat, benChat, cleoChat, team].map { Sample.summary($0) }
        content.preferences.pin(cleoChat.id)
        content.preferences.pin(benChat.id)
        #expect(rows(content).map(\.id) == [benChat.id, cleoChat.id, anaChat.id, team.id])
        #expect(rows(content).map(\.summary.isPinned) == [true, true, false, false])
    }

    @Test func anArchivedConversationIsNeverShownPinned() {
        var archived = benChat
        archived.isArchived = true
        var content = InboxContent()
        content.summaries = [Sample.summary(anaChat), Sample.summary(archived)]
        content.preferences.pin(archived.id)
        let made = rows(content)
        #expect(made.map(\.id) == [anaChat.id, archived.id])
        #expect(made[1].isArchived)
        #expect(!made[1].summary.isPinned)
    }

    @Test func blockedPeopleAreHiddenWhenThePolicySays() {
        var content = InboxContent()
        content.summaries = [Sample.summary(anaChat), Sample.summary(benChat)]
        content.people = People(ContactStore.Snapshot(blockedIDs: [Cast.ben.fingerprint]))
        #expect(rows(content).map(\.id) == [anaChat.id])
        #expect(rows(content, policy: InboxPolicy(hidesBlockedPeople: false)).map(\.id) == [anaChat.id, benChat.id])
    }

    // MARK: What a row shows

    @Test func aRowShowsTheConversationAsTheStoreHasIt() {
        var muted = anaChat
        muted.isMuted = true
        var content = InboxContent()
        content.people = people
        let last = Sample.outgoing("On my way", in: muted.id, to: [Cast.ana], state: .delivered, at: 60)
        content.summaries = [Sample.summary(muted, last: last, unread: 2)]
        let row = rows(content)[0]
        #expect(row.id == muted.id)
        #expect(row.isContact)
        #expect(!row.isRequest)
        #expect(row.summary == ThreadSummary(
            id: muted.id.description,
            title: "Ana",
            lastItem: .init(kind: .text, excerpt: Text(verbatim: "On my way"), date: last.sentDate, status: .delivered),
            unreadCount: 2,
            isMuted: true
        ))
    }

    @Test func aGroupNamesWhoWroteTheLastMessage() {
        var content = InboxContent()
        content.people = people
        content.summaries = [Sample.summary(team, last: Sample.incoming("Hi all", in: team.id, from: Cast.ana, at: 5))]
        #expect(rows(content)[0].summary.lastItem?.author == Text(verbatim: "Ana"))
        content.summaries = [Sample.summary(team, last: Sample.incoming("Hi", in: team.id, from: Cast.cleo, at: 5))]
        #expect(rows(content)[0].summary.lastItem?.author == Text(verbatim: Cast.cleo.fingerprint.formatted(.short)))
        content.summaries = [Sample.summary(team, last: Sample.outgoing("Hi", in: team.id, to: [Cast.ana], at: 5))]
        #expect(rows(content)[0].summary.lastItem?.author == Words.you)
        #expect(rows(content)[0].summary.isGroup)
    }

    @Test func noOneIsNamedInAConversationWithOnePersonOrForADeletedMessage() {
        var content = InboxContent()
        content.people = people
        content.summaries = [
            Sample.summary(anaChat, last: Sample.incoming("Hi", in: anaChat.id, from: Cast.ana, at: 5)),
            Sample.summary(team, last: Sample.incoming("", in: team.id, from: Cast.ana, at: 5, isDeleted: true))
        ]
        let made = rows(content)
        #expect(made[0].summary.lastItem?.author == nil)
        #expect(made[1].summary.lastItem?.author == nil)
        #expect(made[1].summary.lastItem?.kind == .deleted)
    }

    @Test func aGroupIsNamedByItsGroupFoundByItsIdentifier() throws {
        let id = try GroupID(rawRepresentation: Data(repeating: 1, count: 32))
        let state = GroupState(id: id, name: "Climbing", members: [], creator: Cast.user.publicIdentity.fingerprint)
        let climbing = Conversation(group: id.description, participants: [Cast.ana])
        var content = InboxContent()
        content.groups = InboxContent.groupsByID([state])
        content.summaries = [Sample.summary(climbing)]
        #expect(rows(content)[0].summary.title == "Climbing")
    }

    @Test func draftsPresenceAndPicturesShowAsTheAppSetThem() {
        var content = InboxContent()
        content.summaries = [Sample.summary(anaChat)]
        content.drafts[anaChat.id] = "Half written"
        content.presences[anaChat.id] = .composing(.text)
        let made = content.rows(policy: InboxPolicy(), making: making(image: { ImageReference(id: "photo:\($0)") }))
        #expect(made[0].summary.draft == Text(verbatim: "Half written"))
        #expect(made[0].summary.presence == .composing(.text))
        #expect(made[0].summary.image == ImageReference(id: "photo:\(anaChat.id)"))
    }

    @Test func theAppsPreviewDecidesHowAMessageShows() {
        var content = InboxContent()
        let poll = Sample.incoming("poll:1", in: anaChat.id, from: Cast.ana, at: 1)
        content.summaries = [Sample.summary(anaChat, last: poll)]
        let made = content.rows(
            policy: InboxPolicy(),
            making: making(preview: { _ in MessagePreview(kind: .poll, excerpt: "Where to?") })
        )
        #expect(made[0].summary.lastItem?.kind == .poll)
        #expect(made[0].summary.lastItem?.excerpt == Text(verbatim: "Where to?"))
    }

    @Test func marksAndRepliesShowOnlyWhereTheyMean() {
        var mutedTeam = team
        mutedTeam.isMuted = true
        var content = InboxContent()
        content.summaries = [
            Sample.summary(anaChat, unread: 0),
            Sample.summary(mutedTeam, unread: 3),
            Sample.summary(benChat, unread: 2)
        ]
        content.preferences.setUnreadMark(true, for: anaChat.id)
        content.replies = [anaChat.id, mutedTeam.id, benChat.id]
        let made = rows(content)
        #expect(made[0].summary.isMarkedUnread)
        #expect(!made[0].summary.mentionsYou, "Nothing is unread, so no reply is")
        #expect(made[1].summary.mentionsYou)
        #expect(!made[2].summary.mentionsYou, "With one person, every message is to the person")
    }

    @Test func aStrangersRowIsTitledByTheirFingerprintWithTheNameTheyClaimApart() {
        var content = InboxContent()
        content.people = People(ContactStore.Snapshot(
            contacts: [Contact(publicIdentity: Cast.ana, profile: Profile(name: "Mum"), dateAdded: testStart)],
            requests: [ContactRequest(
                direction: .incoming,
                publicIdentity: Cast.cleo,
                profile: Profile(name: "Mum"),
                date: testStart
            )]
        ))
        content.summaries = [Sample.summary(anaChat), Sample.summary(cleoChat)]
        let made = rows(content)
        #expect(made[0].summary.title == "Mum")
        #expect(made[0].claimedName == nil)
        #expect(made[1].summary.title == Cast.cleo.fingerprint.formatted(.short))
        #expect(made[1].claimedName == "Mum")
        #expect(!made[1].isContact)
    }

    @Test func groupConversationsWithoutTheirGroupAreCounted() throws {
        let id = try GroupID(rawRepresentation: Data(repeating: 2, count: 32))
        let state = GroupState(id: id, name: "Climbing", members: [], creator: Cast.user.publicIdentity.fingerprint)
        var content = InboxContent()
        content.groups = InboxContent.groupsByID([state])
        content.summaries = [
            Sample.summary(Conversation(group: id.description, participants: [Cast.ana])),
            Sample.summary(team),
            Sample.summary(anaChat)
        ]
        #expect(content.groupConversationsWithoutGroups(making()) == 1)
    }

    @Test func aNegativeUnreadCountShowsAsNone() {
        var content = InboxContent()
        content.summaries = [Sample.summary(anaChat, unread: -4)]
        content.replies = [anaChat.id]
        #expect(rows(content)[0].summary.unreadCount == 0)
        #expect(!rows(content)[0].summary.mentionsYou)
    }

    @Test func requestsAreMarked() {
        let request = Conversation(with: Cast.cleo, isRequest: true)
        var content = InboxContent()
        content.summaries = [Sample.summary(request)]
        #expect(rows(content)[0].isRequest)
        #expect(!rows(content)[0].isContact)
    }
}
