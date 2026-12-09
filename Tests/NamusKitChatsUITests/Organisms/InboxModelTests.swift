import Foundation
import NamusKitChatsUI
import NamusKitContacts
import NamusKitGroups
import NamusKitIdentity
import NamusKitMessaging
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing

/// An inbox lists the store's conversations, follows the stores, and shows them through its filters.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InboxModelTests {
    let world: World

    init() throws {
        world = try World()
    }

    // MARK: Starting

    @Test func nothingIsReadBeforeTheStart() async throws {
        try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        #expect(!inbox.hasLoaded)
        #expect(inbox.rows.isEmpty)
    }

    @Test func theStartListsConversationsTheMostRecentlyActiveFirstNamedByTheContacts() async throws {
        try await world.addContact(Cast.ana, named: "Ana")
        try await world.addContact(Cast.ben, named: "Ben")
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        try await world.receive("Morning", in: ana, from: Cast.ana, at: 10)
        try await world.send("Evening", in: ben, at: 20, state: .read)
        let inbox = world.inbox()
        await inbox.start()

        #expect(inbox.hasLoaded)
        #expect(inbox.rows.map(\.id) == [ben.id, ana.id])
        #expect(inbox.rows.map(\.summary.title) == ["Ben", "Ana"])
        #expect(inbox.rows[0].summary.lastItem?.status == .read)
        #expect(inbox.rows[1].summary.lastItem?.excerpt == Text(verbatim: "Morning"))
        #expect(inbox.rows[1].summary.unreadCount == 1)
        #expect(inbox.badgeCount == 1)
    }

    @Test func startingTwiceDoesNothingMoreAndAStoppedInboxFollowsAgainOnceStarted() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        await inbox.start()
        #expect(entries("Following the list of conversations") == 1)
        inbox.stop()
        inbox.stop()
        await inbox.start()
        #expect(entries("Following the list of conversations") == 2)
        try await world.receive("Back", in: ana, from: Cast.ana, at: 5)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 1 }
    }

    @Test func aStartThatAStopOvertakesFollowsNothing() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let service = ScriptedInboxService(store: world.store)
        let inbox = world.inbox(service: service)
        service.summariesGate.arm()
        let first = Task { await inbox.start() }
        await service.summariesGate.waitForArrival()
        inbox.stop()
        await inbox.start()
        service.summariesGate.open()
        await first.value

        #expect(service.callCount(of: .summaryUpdates) == 1)
        #expect(entries("Following the list of conversations") == 1)
        #expect(entries("Following the contacts") == 1)
        #expect(entries("Following the groups") == 1)
        try await world.receive("Once", in: ana, from: Cast.ana, at: 1)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 1 }
    }

    /// How many entries say exactly `message`.
    func entries(_ message: String) -> Int {
        world.sink.entries.count { $0.message == message }
    }

    // MARK: Following the stores

    @Test func aMessageThatArrivesMovesItsConversationToTheTop() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        try await world.receive("First", in: ana, from: Cast.ana, at: 1)
        try await world.receive("Second", in: ben, from: Cast.ben, at: 2)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.map(\.id) == [ben.id, ana.id])

        try await world.receive("Third", in: ana, from: Cast.ana, at: 3)
        await waitUntil { inbox.rows.first?.id == ana.id }
        #expect(inbox.rows[0].summary.unreadCount == 2)
        #expect(inbox.rows[0].summary.lastItem?.excerpt == Text(verbatim: "Third"))
    }

    @Test func aNewConversationAppears() async throws {
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.isEmpty)
        let cleo = try await world.direct(with: Cast.cleo)
        await waitUntil { inbox.rows.map(\.id) == [cleo.id] }
    }

    @Test func aContactRenamedRenamesTheirRow() async throws {
        try await world.addContact(Cast.ana, named: "Ana")
        try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == "Ana")

        try await world.contacts.update(Cast.ana.fingerprint) { $0.nickname = "Mum" }
        await waitUntil { inbox.rows.first?.summary.title == "Mum" }
    }

    @Test func blockingSomeoneHidesTheirConversation() async throws {
        let ana = try await world.direct(with: Cast.ana)
        try await world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.count == 2)

        try await world.contacts.block(Cast.ben.fingerprint)
        await waitUntil { inbox.rows.map(\.id) == [ana.id] }
    }

    @Test func aGroupRenamedRenamesItsRow() async throws {
        let report = try await world.groups.create(named: "Climbing", members: [Cast.ana, Cast.ben])
        let group = try await world.group(report.state.id.description, with: [Cast.ana, Cast.ben])
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == "Climbing")
        #expect(inbox.rows.first?.isGroup == true)

        _ = try await world.groups.apply(.rename("Bouldering"), to: report.state.id)
        await waitUntil { inbox.rows.first { $0.id == group.id }?.summary.title == "Bouldering" }
    }

    @Test func withoutContactsPeopleAreNamedByTheirFingerprints() async throws {
        try await world.addContact(Cast.ana, named: "Ana")
        try await world.direct(with: Cast.ana)
        let inbox = world.inbox(withContacts: false)
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == Cast.ana.fingerprint.formatted(.short))
        #expect(inbox.filters == [.all, .unread, .groups])
    }

    @Test func anUnreadReplyToThePersonIsMarkedAndCountsEvenWhenMuted() async throws {
        let team = try await world.group("team", with: [Cast.ana, Cast.ben])
        let mine = try await world.send("Lunch?", in: team, at: 1, id: "mine")
        let inbox = world.inbox()
        await inbox.start()
        try await inbox.mute(team.id)
        #expect(inbox.badgeCount == 0)

        try await world.receive("Yes!", in: team, from: Cast.ana, at: 2, replyingTo: mine.id)
        await waitUntil { inbox.rows.first?.summary.mentionsYou == true }
        #expect(inbox.badgeCount == 1)

        try await world.receive("Plain", in: team, from: Cast.ben, at: 3)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 2 }
        #expect(inbox.rows.first?.summary.mentionsYou == true)

        try await inbox.markRead(team.id)
        #expect(inbox.rows.first?.summary.mentionsYou == false)
        #expect(inbox.badgeCount == 0)
    }

    @Test func aReplyInAConversationWithOnePersonIsNoMention() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let mine = try await world.send("Lunch?", in: ana, at: 1, id: "mine")
        let inbox = world.inbox()
        await inbox.start()
        try await inbox.mute(ana.id)
        try await world.receive("Yes!", in: ana, from: Cast.ana, at: 2, replyingTo: mine.id)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 1 }
        #expect(inbox.rows.first?.summary.mentionsYou == false)
        #expect(inbox.badgeCount == 0)
    }

    @Test func aGroupsConversationKeyedTheAppsOwnWayIsNamedThroughItsMapping() async throws {
        let report = try await world.groups.create(named: "Climbing", members: [Cast.ana, Cast.ben])
        let groupID = report.state.id
        try await world.group("climbing", with: [Cast.ana, Cast.ben])
        let clock = world.clock
        let inbox = InboxModel(
            store: world.store,
            groups: world.groups,
            files: world.files,
            clock: clock,
            groupID: { $0 == .group("climbing") ? groupID : nil },
            log: world.log
        )
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == "Climbing")
        #expect(entries("1 group conversations match no group, so they show by their titles or members") == 0)

        let standard = world.inbox()
        await standard.start()
        #expect(standard.rows.first?.summary.title != "Climbing")
        #expect(entries("1 group conversations match no group, so they show by their titles or members") == 1)
    }

    @Test func aReplyToSomeoneElseIsNoMention() async throws {
        let team = try await world.group("team", with: [Cast.ana, Cast.ben])
        let theirs = try await world.receive("Lunch?", in: team, from: Cast.ben, at: 1, id: "theirs")
        let inbox = world.inbox()
        await inbox.start()
        try await world.receive("Yes!", in: team, from: Cast.ana, at: 2, replyingTo: theirs.id)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 2 }
        #expect(inbox.rows.first?.summary.mentionsYou == false)
    }

    // MARK: What only the app knows

    @Test func presenceAndDraftsShowOnTheirRow() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()

        inbox.setPresence(.composing(.text), for: ana.id)
        inbox.setDraft("  Half\nwritten ", for: ana.id)
        #expect(inbox.rows[0].summary.presence == .composing(.text))
        #expect(inbox.rows[0].summary.draft == Text(verbatim: "Half written"))

        inbox.setPresence(.hidden, for: ana.id)
        inbox.setDraft(" ", for: ana.id)
        #expect(inbox.rows[0].summary.presence == .hidden)
        #expect(inbox.rows[0].summary.draft == nil)
    }

    @Test func presenceAndDraftsReachTheirRowInEveryListAndSearch() async throws {
        try await world.addContact(Cast.ana, named: "Ana")
        try await world.addContact(Cast.ben, named: "Ben")
        let ana = try await world.direct(with: Cast.ana)
        try await world.direct(with: Cast.ben)
        let inbox = world.inbox(withIndex: false)
        await inbox.start()
        inbox.filter = .contacts
        inbox.searchText = "Ana"
        #expect(inbox.searchResults.conversations.map(\.id) == [ana.id])

        inbox.setPresence(.composing(.text), for: ana.id)
        inbox.setDraft("Soon", for: ana.id)
        let row = try #require(inbox.rows(matching: .all).first { $0.id == ana.id })
        #expect(row.summary.presence == .composing(.text))
        #expect(row.summary.draft == Text(verbatim: "Soon"))
        #expect(inbox.rows.first { $0.id == ana.id } == row)
        #expect(inbox.searchResults.conversations.first?.row == row)
        #expect(inbox.rows.map(\.id).contains(ana.id))
    }

    @Test func theAppsPreviewShowsItsMessages() async throws {
        let ana = try await world.direct(with: Cast.ana)
        try await world.receive("poll:7", in: ana, from: Cast.ana, at: 1)
        let inbox = world.inbox(preview: { message in
            guard message.body.text.hasPrefix("poll:") else { return MessagePreview(message) }
            return MessagePreview(kind: .poll, excerpt: "Where?")
        })
        await inbox.start()
        #expect(inbox.rows[0].summary.lastItem?.kind == .poll)
        #expect(inbox.rows[0].summary.lastItem?.excerpt == Text(verbatim: "Where?"))
    }

}

// MARK: - Filters and opening

extension InboxModelTests {

    @Test func eachFilterShowsItsRows() async throws {
        try await world.addContact(Cast.ana, named: "Ana")
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        let archived = try await world.direct(with: Cast.cleo, isArchived: true)
        let request = try await world.direct(with: Cast.dev, isRequest: true)
        let team = try await world.group("team", with: [Cast.ana, Cast.ben])
        try await world.receive("Unread", in: ben, from: Cast.ben, at: 5)
        let inbox = world.inbox()
        await inbox.start()

        #expect(Set(inbox.rows.map(\.id)) == [ana.id, ben.id, team.id])
        inbox.filter = .unread
        #expect(inbox.rows.map(\.id) == [ben.id])
        inbox.filter = .groups
        #expect(inbox.rows.map(\.id) == [team.id])
        inbox.filter = .contacts
        #expect(inbox.rows.map(\.id) == [ana.id])
        inbox.filter = .archived
        #expect(inbox.rows.map(\.id) == [archived.id])
        inbox.filter = .requests
        #expect(inbox.rows.map(\.id) == [request.id])
        #expect(inbox.rows(matching: .archived).map(\.id) == [archived.id])
        #expect(inbox.rows(matching: .requests).first?.isRequest == true)
    }

    @Test func theFilterBarOffersTheStandardFiltersThenFolders() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.filters == [.all, .unread, .contacts, .groups])
        let folder = try await inbox.createFolder(named: "Family", with: [ana.id])
        #expect(inbox.filters == [.all, .unread, .contacts, .groups, .folder(folder.id)])
        #expect(inbox.title(for: .folder(folder.id)) == Text(verbatim: "Family"))
        #expect(inbox.title(for: .folder(UUID())) == Text(verbatim: ""))
        #expect(inbox.title(for: .unread) != Text(verbatim: ""))
    }

    @Test func aFolderThatIsntThereGivesWayToAllAtOnceAsARemovedOneDoes() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        inbox.filter = .folder(UUID())
        #expect(inbox.filter == .all)
        #expect(inbox.rows.map(\.id) == [ana.id])

        let folder = try await inbox.createFolder(named: "Family", with: [ana.id])
        inbox.filter = .folder(folder.id)
        #expect(inbox.rows.map(\.id) == [ana.id])
        try await inbox.removeFolder(folder.id)
        #expect(inbox.filter == .all)
        #expect(inbox.rows.map(\.id) == [ana.id])
    }

    // MARK: Opening

    @Test func openingAConversationTakesOffItsUnreadMark() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        try await inbox.markUnread(ana.id)
        #expect(inbox.rows[0].isUnread)

        inbox.selection = ana.id
        #expect(!inbox.rows[0].isUnread)
        inbox.selection = nil
        #expect(!inbox.rows[0].isUnread)
    }
}
