import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitUI
import SwiftUI
import Testing

/// An inbox lists the service's conversations, follows the service, and shows them through its filters.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InboxModelTests {
    let world = World()

    // MARK: Starting

    @Test func nothingIsReadBeforeTheStart() {
        world.direct(with: Cast.ana)
        let inbox = world.inbox()
        #expect(!inbox.hasLoaded)
        #expect(inbox.rows.isEmpty)
    }

    @Test func theStartListsConversationsTheMostRecentlyActiveFirstNamedByTheDirectory() async throws {
        world.addContact(Cast.ana, named: "Ana")
        world.addContact(Cast.ben, named: "Ben")
        let ana = world.direct(with: Cast.ana)
        let ben = world.direct(with: Cast.ben)
        try await world.receive("Morning", in: ana, from: Cast.ana, at: 10)
        try await world.send("Evening", in: ben, at: 20, status: .read)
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
        let ana = world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        await inbox.start()
        #expect(entries("Following the list of conversations") == 1)
        inbox.stop()
        inbox.stop()
        await inbox.start()
        #expect(entries("Following the list of conversations") == 2)
        try await world.receive("Back", in: ana, from: Cast.ana, at: 5)
        #expect(await eventually { inbox.rows.first?.summary.unreadCount == 1 })
    }

    @Test func aStartThatAStopOvertakesFollowsNothing() async throws {
        let ana = world.direct(with: Cast.ana)
        let inbox = world.inbox()
        world.store.summariesGate.arm()
        let first = Task { await inbox.start() }
        await world.store.summariesGate.waitForArrival()
        inbox.stop()
        await inbox.start()
        world.store.summariesGate.open()
        await first.value

        #expect(world.store.callCount(of: .summaryUpdates) == 1)
        #expect(entries("Following the list of conversations") == 1)
        try await world.receive("Once", in: ana, from: Cast.ana, at: 1)
        #expect(await eventually { inbox.rows.first?.summary.unreadCount == 1 })
    }

    /// How many entries say exactly `message`.
    func entries(_ message: String) -> Int {
        world.sink.entries.count { $0.message == message }
    }

    // MARK: Following the service

    @Test func aMessageThatArrivesMovesItsConversationToTheTop() async throws {
        let ana = world.direct(with: Cast.ana)
        let ben = world.direct(with: Cast.ben)
        try await world.receive("First", in: ana, from: Cast.ana, at: 1)
        try await world.receive("Second", in: ben, from: Cast.ben, at: 2)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.map(\.id) == [ben.id, ana.id])

        try await world.receive("Third", in: ana, from: Cast.ana, at: 3)
        #expect(await eventually { inbox.rows.first?.id == ana.id })
        #expect(inbox.rows[0].summary.unreadCount == 2)
        #expect(inbox.rows[0].summary.lastItem?.excerpt == Text(verbatim: "Third"))
    }

    @Test func aNewConversationAppears() async {
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.isEmpty)
        let cleo = world.direct(with: Cast.cleo)
        #expect(await eventually { inbox.rows.map(\.id) == [cleo.id] })
    }

    @Test func aGroupRenamedRenamesItsRow() async {
        let team = world.group("team", with: [Cast.ana, Cast.ben], name: "Climbing")
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == "Climbing")
        #expect(inbox.rows.first?.isGroup == true)

        world.directory.groups[team.id]?.name = "Bouldering"
        inbox.directory = world.directory
        #expect(inbox.rows.first?.summary.title == "Bouldering")
    }

    @Test func aGroupConversationTheDirectoryDoesntKnowShowsByItsTitleAndIsNotedOnce() async {
        let unknown = Sample.group("unknown", title: "Old crew")
        world.store.save(unknown)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == "Old crew")
        #expect(inbox.rows.first?.isGroup == true)
        let note = "1 group conversations have no group in the directory, so they show by their titles"
        #expect(entries(note) == 1)

        world.directory.groups[unknown.id] = InboxGroup(name: "Crew")
        inbox.directory = world.directory
        #expect(inbox.rows.first?.summary.title == "Crew")
        #expect(entries("0 group conversations have no group in the directory, so they show by their titles") == 1)
    }

    @Test func anUnreadReplyToThePersonIsMarkedAndCountsEvenWhenMuted() async throws {
        let team = world.group("team", with: [Cast.ana, Cast.ben])
        let mine = try await world.send("Lunch?", in: team, at: 1, id: "mine")
        let inbox = world.inbox()
        await inbox.start()
        try await inbox.mute(team.id)
        #expect(inbox.badgeCount == 0)

        try await world.receive("Yes!", in: team, from: Cast.ana, at: 2, replyingTo: mine.key.id)
        #expect(await eventually { inbox.rows.first?.summary.mentionsYou == true })
        #expect(inbox.badgeCount == 1)

        try await world.receive("Plain", in: team, from: Cast.ben, at: 3)
        #expect(await eventually { inbox.rows.first?.summary.unreadCount == 2 })
        #expect(inbox.rows.first?.summary.mentionsYou == true)

        try await inbox.markRead(team.id)
        #expect(inbox.rows.first?.summary.mentionsYou == false)
        #expect(inbox.badgeCount == 0)
    }

    @Test func aReplyInAConversationWithOnePersonIsNoMention() async throws {
        let ana = world.direct(with: Cast.ana)
        let mine = try await world.send("Lunch?", in: ana, at: 1, id: "mine")
        let inbox = world.inbox()
        await inbox.start()
        try await inbox.mute(ana.id)
        try await world.receive("Yes!", in: ana, from: Cast.ana, at: 2, replyingTo: mine.key.id)
        #expect(await eventually { inbox.rows.first?.summary.unreadCount == 1 })
        #expect(inbox.rows.first?.summary.mentionsYou == false)
        #expect(inbox.badgeCount == 0)
    }

    @Test func aReplyToSomeoneElseIsNoMention() async throws {
        let team = world.group("team", with: [Cast.ana, Cast.ben])
        let theirs = try await world.receive("Lunch?", in: team, from: Cast.ben, at: 1, id: "theirs")
        let inbox = world.inbox()
        await inbox.start()
        try await world.receive("Yes!", in: team, from: Cast.ana, at: 2, replyingTo: theirs.key.id)
        #expect(await eventually { inbox.rows.first?.summary.unreadCount == 2 })
        #expect(inbox.rows.first?.summary.mentionsYou == false)
    }

    // MARK: What only the app knows

    @Test func presenceAndDraftsShowOnTheirRow() async {
        let ana = world.direct(with: Cast.ana)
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
        world.addContact(Cast.ana, named: "Ana")
        world.addContact(Cast.ben, named: "Ben")
        let ana = world.direct(with: Cast.ana)
        world.direct(with: Cast.ben)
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
        let ana = world.direct(with: Cast.ana)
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
        world.addContact(Cast.ana, named: "Ana")
        let ana = world.direct(with: Cast.ana)
        let ben = world.direct(with: Cast.ben)
        let archived = world.direct(with: Cast.cleo, isArchived: true)
        let request = world.direct(with: Cast.dev, isRequest: true)
        let team = world.group("team", with: [Cast.ana, Cast.ben])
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
        let ana = world.direct(with: Cast.ana)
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
        let ana = world.direct(with: Cast.ana)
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

    // MARK: The app's own filters

    /// A filter of the app's that shows the conversation with `person`.
    func only(_ person: PersonID, id: String = "selling", title: String = "Selling") -> InboxFilter {
        .custom(id: id, title: Text(verbatim: title), matches: { $0.person == person })
    }

    @Test func customFiltersSitBetweenKitFiltersAndFolders() async throws {
        let ana = world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.customFilters.isEmpty)
        let folder = try await inbox.createFolder(named: "Family", with: [ana.id])
        let buying = only(Cast.ben, id: "buying", title: "Buying")
        inbox.customFilters = [only(Cast.ana), .unread, only(Cast.ben, title: "Again"), buying]
        #expect(inbox.customFilters == [only(Cast.ana), buying])
        #expect(inbox.filters == [.all, .unread, .contacts, .groups, only(Cast.ana), buying, .folder(folder.id)])
    }

    @Test func customFilterNamesItself() async {
        let inbox = world.inbox()
        await inbox.start()
        let selling = only(Cast.ana)
        inbox.customFilters = [selling]
        #expect(inbox.title(for: selling) == Text(verbatim: "Selling"))
    }

    @Test func aCustomFilterShowsTheMainListRowsItMatches() async {
        let ana = world.direct(with: Cast.ana)
        world.direct(with: Cast.ben)
        world.direct(with: Cast.ana, about: Sample.subject("bike"), isArchived: true)
        let inbox = world.inbox()
        await inbox.start()
        inbox.customFilters = [only(Cast.ana)]
        inbox.filter = only(Cast.ana)
        #expect(inbox.rows.map(\.id) == [ana.id])
        #expect(inbox.rows(matching: only(Cast.ana)).map(\.id) == [ana.id])
    }

    @Test func removedSelectedCustomFilterFallsBackToAll() async {
        world.direct(with: Cast.ana)
        world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()
        inbox.customFilters = [only(Cast.ana)]
        inbox.filter = only(Cast.ana)
        #expect(inbox.rows.count == 1)

        inbox.customFilters = []
        #expect(inbox.filter == .all)
        #expect(inbox.rows.count == 2)

        inbox.filter = only(Cast.ana)
        #expect(inbox.filter == .all, "A filter the app didn't set gives way to all at once")
        #expect(inbox.rows.count == 2)
    }

    @Test func settingCustomFiltersAgainRefilters() async {
        let ana = world.direct(with: Cast.ana)
        let ben = world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()
        inbox.customFilters = [only(Cast.ana)]
        inbox.filter = only(Cast.ana)
        #expect(inbox.rows.map(\.id) == [ana.id])

        inbox.customFilters = [only(Cast.ben)]
        #expect(inbox.filter == only(Cast.ben))
        #expect(inbox.rows.map(\.id) == [ben.id])
    }

    // MARK: Opening

    @Test func openingAConversationTakesOffItsUnreadMark() async throws {
        let ana = world.direct(with: Cast.ana)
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
