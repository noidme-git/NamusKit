import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitChatsUI

/// How an inbox's rows are made from the service's list, the app's directory and the person's preferences.
struct InboxContentTests {
    let anaChat = Sample.direct(with: Cast.ana)
    let benChat = Sample.direct(with: Cast.ben)
    let cleoChat = Sample.direct(with: Cast.cleo)
    let team = Sample.group("team")

    /// Ana and Ben in the contacts, and the team of the two of them.
    var directory: TestDirectory {
        var directory = TestDirectory()
        directory.addContact(Cast.ana, named: "Ana")
        directory.addContact(Cast.ben, named: "Ben")
        directory.groups[team.id] = InboxGroup(members: [Cast.ana, Cast.ben])
        return directory
    }

    func content(_ directory: TestDirectory? = nil) -> InboxContent {
        InboxContent(directory: directory ?? self.directory)
    }

    func rows(
        _ content: InboxContent,
        policy: InboxPolicy = InboxPolicy(),
        preview: (MessageRecord) -> MessagePreview = MessagePreview.init
    ) -> [InboxRow] {
        content.rows(policy: policy, preview: preview)
    }

    // MARK: Order

    @Test func pinnedRowsComeFirstTheLatestPinnedAtTheTopThenTheServiceOrder() {
        var content = content()
        content.summaries = [anaChat, benChat, cleoChat, team].map { Sample.summary($0) }
        content.preferences.pin(cleoChat.id)
        content.preferences.pin(benChat.id)
        #expect(rows(content).map(\.id) == [benChat.id, cleoChat.id, anaChat.id, team.id])
        #expect(rows(content).map(\.summary.isPinned) == [true, true, false, false])
    }

    @Test func anArchivedConversationIsNeverShownPinned() {
        var archived = benChat
        archived.isArchived = true
        var content = content()
        content.summaries = [Sample.summary(anaChat), Sample.summary(archived)]
        content.preferences.pin(archived.id)
        let made = rows(content)
        #expect(made.map(\.id) == [anaChat.id, archived.id])
        #expect(made[1].isArchived)
        #expect(!made[1].summary.isPinned)
    }

    @Test func blockedPeopleAreHiddenWhenThePolicySays() {
        var directory = directory
        directory.setBlocked(true, Cast.ben)
        var content = content(directory)
        content.summaries = [Sample.summary(anaChat), Sample.summary(benChat)]
        #expect(rows(content).map(\.id) == [anaChat.id])
        #expect(rows(content, policy: InboxPolicy(hidesBlockedPeople: false)).map(\.id) == [anaChat.id, benChat.id])
    }

    // MARK: What a row shows

    @Test func aRowShowsTheConversationAsTheServiceHasIt() {
        var content = content()
        let last = Sample.outgoing("On my way", in: anaChat.id, status: .delivered, at: 60)
        content.summaries = [Sample.summary(anaChat, last: last, unread: 2, isMuted: true)]
        let row = rows(content)[0]
        #expect(row.id == anaChat.id)
        #expect(row.person == Cast.ana)
        #expect(row.isContact)
        #expect(!row.isRequest)
        #expect(row.summary == ThreadSummary(
            id: anaChat.id.rawValue,
            title: "Ana",
            colorSeed: Cast.ana.rawValue,
            lastItem: .init(
                kind: .text,
                excerpt: Text(verbatim: "On my way"),
                date: last.historyDate,
                status: .delivered
            ),
            unreadCount: 2,
            isMuted: true
        ))
    }

    @Test func aPersonsAvatarIsColouredAsTheConversationScreenColoursThem() {
        var seeded = directory
        seeded.people[Cast.ben]?.colorSeed = "ben-blue"
        var content = content(seeded)
        let aboutBike = Sample.direct(with: Cast.ana, about: Sample.subject("bike"))
        content.summaries = [anaChat, aboutBike, benChat, team].map { Sample.summary($0) }
        let seeds = rows(content).map(\.summary.colorSeed)
        #expect(seeds == ["ana", "ana", "ben-blue", team.id.rawValue])
        #expect(seeds[0] == AuthorSummary(id: Cast.ana, name: "Ana").colorSeed)
    }

    @Test func aRowIsMutedByItsOwnMuteOrItsPersonsUntilTheLaterEnds() {
        let hour: TimeInterval = 60 * 60
        var content = content()
        content.date = testStart
        content.summaries = [
            ConversationRecord.Summary(conversation: anaChat, unreadCount: 2, muteEnd: testStart + hour),
            ConversationRecord.Summary(
                conversation: benChat,
                unreadCount: 1,
                muteEnd: testStart + hour,
                personMuteEnd: testStart + 2 * hour
            ),
            ConversationRecord.Summary(conversation: cleoChat, unreadCount: 3, muteEnd: testStart - hour),
            ConversationRecord.Summary(conversation: team, unreadCount: 1)
        ]
        var made = rows(content)
        #expect(made.map(\.muteEnd) == [testStart + hour, testStart + 2 * hour, nil, nil])
        #expect(made.map(\.summary.isMuted) == [true, true, false, false])
        #expect(made.map(\.summary.unreadCount) == [2, 1, 3, 1])
        #expect(InboxCounts.badgeCount(of: made) == 2)
        #expect(content.nextMuteEnd() == testStart + hour)

        content.date = testStart + hour
        made = rows(content)
        #expect(made.map(\.summary.isMuted) == [false, true, false, false])
        #expect(InboxCounts.badgeCount(of: made) == 3)
        #expect(content.nextMuteEnd() == testStart + 2 * hour)
    }

    @Test func aGroupNamesWhoWroteTheLastMessage() {
        var content = content()
        content.summaries = [Sample.summary(team, last: Sample.incoming("Hi all", in: team.id, from: Cast.ana, at: 5))]
        #expect(rows(content)[0].summary.lastItem?.author == Text(verbatim: "Ana"))
        content.summaries = [Sample.summary(team, last: Sample.incoming("Hi", in: team.id, from: Cast.cleo, at: 5))]
        #expect(rows(content)[0].summary.lastItem?.author == Text(verbatim: TestDirectory.strangerName(Cast.cleo)))
        content.summaries = [Sample.summary(team, last: Sample.outgoing("Hi", in: team.id, at: 5))]
        #expect(rows(content)[0].summary.lastItem?.author == Words.you)
        #expect(rows(content)[0].summary.isGroup)
        #expect(rows(content)[0].person == nil)
    }

    @Test func noOneIsNamedInAConversationWithOnePersonOrForADeletedMessage() {
        var content = content()
        content.summaries = [
            Sample.summary(anaChat, last: Sample.incoming("Hi", in: anaChat.id, from: Cast.ana, at: 5)),
            Sample.summary(team, last: Sample.incoming("", in: team.id, from: Cast.ana, at: 5, isDeleted: true))
        ]
        let made = rows(content)
        #expect(made[0].summary.lastItem?.author == nil)
        #expect(made[1].summary.lastItem?.author == nil)
        #expect(made[1].summary.lastItem?.kind == .deleted)
    }

    @Test func aGroupIsNamedByTheDirectorysGroup() {
        var directory = directory
        directory.groups[team.id] = InboxGroup(name: "Climbing", members: [Cast.ana])
        var content = content(directory)
        content.summaries = [Sample.summary(team)]
        #expect(rows(content)[0].summary.title == "Climbing")
    }

    @Test func unnamedGroupNamedByItsMembers() {
        var content = content()
        content.summaries = [Sample.summary(team)]
        #expect(rows(content)[0].summary.title == ["Ana", "Ben"].formatted(.list(type: .and)))
    }

    @Test func picturesComeFromTheDirectory() {
        var directory = directory
        directory.people[Cast.ana]?.image = ImageReference(id: "photo:ana")
        directory.people[Cast.ana]?.colorSeed = "seed:ana"
        directory.groups[team.id]?.image = ImageReference(id: "photo:team")
        var content = content(directory)
        content.summaries = [Sample.summary(anaChat), Sample.summary(team)]
        let made = rows(content)
        #expect(made[0].summary.image == ImageReference(id: "photo:ana"))
        #expect(made[0].summary.colorSeed == "seed:ana")
        #expect(made[1].summary.image == ImageReference(id: "photo:team"))
    }

    @Test func draftsAndPresenceShowAsTheAppSetThem() {
        var content = content()
        content.summaries = [Sample.summary(anaChat)]
        content.drafts[anaChat.id] = "Half written"
        content.presences[anaChat.id] = .composing(.text)
        let made = rows(content)
        #expect(made[0].summary.draft == Text(verbatim: "Half written"))
        #expect(made[0].summary.presence == .composing(.text))
    }

    @Test func theAppsPreviewDecidesHowAMessageShows() {
        var content = content()
        let poll = Sample.incoming("poll:1", in: anaChat.id, from: Cast.ana, at: 1)
        content.summaries = [Sample.summary(anaChat, last: poll)]
        let made = rows(content, preview: { _ in MessagePreview(kind: .poll, excerpt: "Where to?") })
        #expect(made[0].summary.lastItem?.kind == .poll)
        #expect(made[0].summary.lastItem?.excerpt == Text(verbatim: "Where to?"))
    }

    @Test func marksAndRepliesShowOnlyWhereTheyMean() {
        var content = content()
        content.summaries = [
            Sample.summary(anaChat, unread: 0),
            Sample.summary(team, unread: 3, isMuted: true),
            Sample.summary(benChat, unread: 2)
        ]
        content.preferences.setUnreadMark(true, for: anaChat.id)
        content.replies = [anaChat.id, team.id, benChat.id]
        let made = rows(content)
        #expect(made[0].summary.isMarkedUnread)
        #expect(!made[0].summary.mentionsYou, "Nothing is unread, so no reply is")
        #expect(made[1].summary.mentionsYou)
        #expect(!made[2].summary.mentionsYou, "With one person, every message is to the person")
    }

    @Test func aStrangersRowIsTitledByTheAppWithTheNameTheyClaimApart() {
        var directory = directory
        directory.people[Cast.ana] = InboxPerson(name: "Mum", isContact: true)
        directory.people[Cast.cleo] = InboxPerson(name: "5f3a 91c2", claimedName: "Mum")
        var content = content(directory)
        content.summaries = [Sample.summary(anaChat), Sample.summary(cleoChat)]
        let made = rows(content)
        #expect(made[0].summary.title == "Mum")
        #expect(made[0].claimedName == nil)
        #expect(made[1].summary.title == "5f3a 91c2")
        #expect(made[1].claimedName == "Mum")
        #expect(!made[1].isContact)
    }

    @Test func aBlankClaimIsNone() {
        var directory = directory
        directory.people[Cast.cleo] = InboxPerson(name: "5f3a 91c2", claimedName: " ")
        var content = content(directory)
        content.summaries = [Sample.summary(cleoChat)]
        #expect(rows(content)[0].claimedName == nil)
    }

    @Test func groupConversationsWithoutTheirGroupAreCounted() {
        var content = content()
        content.summaries = [
            Sample.summary(team),
            Sample.summary(Sample.group("unknown")),
            Sample.summary(anaChat)
        ]
        #expect(content.groupConversationsWithoutGroups() == 1)
    }

    @Test func aNegativeUnreadCountShowsAsNone() {
        var content = content()
        content.summaries = [Sample.summary(anaChat, unread: -4)]
        content.replies = [anaChat.id]
        #expect(rows(content)[0].summary.unreadCount == 0)
        #expect(!rows(content)[0].summary.mentionsYou)
    }

    @Test func requestsAreMarked() {
        let request = Sample.direct(with: Cast.cleo, isRequest: true)
        var content = content()
        content.summaries = [Sample.summary(request)]
        #expect(rows(content)[0].isRequest)
        #expect(!rows(content)[0].isContact)
    }
}
