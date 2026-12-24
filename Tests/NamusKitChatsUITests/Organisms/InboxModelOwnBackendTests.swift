import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitSearch
import NamusKitUI
import SwiftUI
import Synchronization
import Testing

/// An inbox on an app's own backend: a service, a directory and a search in the app's identifiers, with no domain kit
/// behind them. This file imports none.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InboxModelOwnBackendTests {
    let world = World()

    @Test func listsNamesAndFiltersInAppIDs() async throws {
        world.addContact(Cast.ana, named: "Ana")
        let ana = world.direct(with: Cast.ana)
        let ben = world.direct(with: Cast.ben)
        let team = world.group("team", with: [Cast.ana, Cast.ben], name: "Climbing")
        try await world.receive("Morning", in: ana, from: Cast.ana, at: 1)
        try await world.send("Evening", in: ben, at: 2, status: .read)
        try await world.receive("Ropes?", in: team, from: Cast.ben, at: 3)
        let inbox = world.inbox()
        await inbox.start()

        #expect(inbox.rows.map(\.id) == [team.id, ben.id, ana.id])
        #expect(inbox.rows.map(\.summary.title) == ["Climbing", TestDirectory.strangerName(Cast.ben), "Ana"])
        #expect(inbox.rows.map(\.person) == [nil, Cast.ben, Cast.ana])
        #expect(inbox.rows[0].summary.lastItem?.author == Text(verbatim: TestDirectory.strangerName(Cast.ben)))
        #expect(inbox.rows[1].summary.lastItem?.status == .read)
        #expect(inbox.rows[2].summary.unreadCount == 1)
        inbox.filter = .contacts
        #expect(inbox.rows.map(\.id) == [ana.id])
        inbox.filter = .groups
        #expect(inbox.rows.map(\.id) == [team.id])
    }

    @Test func newDirectoryRenamesRows() async throws {
        world.addContact(Cast.ana, named: "Ana")
        world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == "Ana")

        world.addContact(Cast.ana, named: "Mum")
        inbox.directory = world.directory
        #expect(inbox.rows.first?.summary.title == "Mum")
        #expect(world.sink.entries.contains { $0.message == "The directory changed" })
    }

    @Test func subjectLineFromDirectory() async throws {
        let bike = Sample.subject("listing-42")
        world.directory.subjects[bike] = ThreadSummary.Subject(Text(verbatim: "Red bike"))
        world.addContact(Cast.ana, named: "Ana")
        let about = world.direct(with: Cast.ana, about: bike)
        let plain = world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()

        let row = try #require(inbox.rows.first { $0.id == about.id })
        #expect(row.summary.title == "Ana", "A row about a subject is named by its person")
        #expect(row.person == Cast.ana)
        #expect(row.subject == bike)
        #expect(row.summary.subject == ThreadSummary.Subject(Text(verbatim: "Red bike")))
        #expect(inbox.rows.first { $0.id == plain.id }?.summary.subject == nil)
    }

    @Test func blockedPeopleHiddenByDirectory() async throws {
        let ana = world.direct(with: Cast.ana)
        world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.count == 2)

        world.directory.setBlocked(true, Cast.ben)
        inbox.directory = world.directory
        #expect(inbox.rows.map(\.id) == [ana.id])
    }

    @Test func ownSearchFindsMessages() async throws {
        world.addContact(Cast.ana, named: "Ana")
        let ana = world.direct(with: Cast.ana)
        let found = Sample.incoming("north gate", in: ana.id, from: Cast.ana, at: 1, id: "m1")
        world.store.add(found)
        let search = FixedSearch(results: [
            MessageSearchResult(key: found.key, snippet: HighlightedText(text: "north gate"), date: found.sentDate)
        ])
        let inbox = world.inbox(search: search)
        await inbox.start()

        inbox.searchText = "gate"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        #expect(await eventually { !inbox.isSearchingMessages })
        #expect(inbox.searchResults.messages.map(\.id) == [found.key])
        #expect(inbox.searchResults.messages.first?.row.id == ana.id)
        #expect(search.asked == [[ana.id]])
    }

    // MARK: Ruling 14: how the inbox names a person

    @Test func aStrangerIsTitledByTheAppsNameWithTheirClaimApart() async throws {
        world.directory.people[Cast.cleo] = InboxPerson(name: "5f3a 91c2", claimedName: "Mum")
        world.direct(with: Cast.cleo)
        let inbox = world.inbox()
        await inbox.start()
        #expect(inbox.rows.first?.summary.title == "5f3a 91c2")
        #expect(inbox.rows.first?.claimedName == "Mum")
    }

    @Test func checksAndAHighlightComeFromTheDirectory() async throws {
        world.directory.people[Cast.ana] = InboxPerson(
            name: "Ana",
            verifications: [.phone],
            highlight: Highlight(Text(verbatim: "Top rated"))
        )
        world.direct(with: Cast.ana)
        let team = world.group("team", with: [Cast.ana])
        try await world.receive("Hi", in: team, from: Cast.ana, at: 1)
        let inbox = world.inbox()
        await inbox.start()
        let direct = try #require(inbox.rows.first { !$0.isGroup })
        #expect(direct.summary.verifications == [.phone])
        #expect(direct.summary.highlight == Highlight(Text(verbatim: "Top rated")))
        let group = try #require(inbox.rows.first { $0.isGroup })
        #expect(group.summary.verifications.isEmpty, "A group's row claims nothing about its members")
        #expect(group.summary.highlight == nil)
    }

    @Test func beingAContactDrivesOnlyTheContactsFilter() async throws {
        world.directory.people[Cast.ana] = InboxPerson(name: "Ana", isContact: true, claimedName: "Annie")
        world.directory.people[Cast.ben] = InboxPerson(name: "Ben")
        let ana = world.direct(with: Cast.ana)
        world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()
        let row = try #require(inbox.rows.first { $0.id == ana.id })
        #expect(row.summary.title == "Ana")
        #expect(row.isContact)
        #expect(row.claimedName == "Annie", "The app decides who has a claim; the kit only shows it apart")
        inbox.filter = .contacts
        #expect(inbox.rows.map(\.id) == [ana.id])
    }

    @Test func anAppWithoutContactsOrGroupsLeavesTheirFiltersOut() async throws {
        let inbox = world.inbox(policy: InboxPolicy(standardFilters: [.unread, .all, .unread, .archived]))
        await inbox.start()
        #expect(inbox.filters == [.unread, .all])
    }
}

/// A search an app runs on its own server: it gives what the test set, and keeps which conversations it was asked
/// about.
private final class FixedSearch: MessageSearch {
    private let results: [MessageSearchResult]
    private let askedAbout = Mutex<[Set<ConversationRecord.ID>]>([])

    init(results: [MessageSearchResult]) {
        self.results = results
    }

    /// The conversations each search was asked to look in.
    var asked: [Set<ConversationRecord.ID>] {
        askedAbout.withLock { $0 }
    }

    func messages(
        matching query: NamusKitSearch.SearchQuery,
        in conversations: Set<ConversationRecord.ID>?,
        limit: Int
    ) async throws -> [MessageSearchResult] {
        askedAbout.withLock { $0.append(conversations ?? []) }
        return Array(results.prefix(limit))
    }
}
