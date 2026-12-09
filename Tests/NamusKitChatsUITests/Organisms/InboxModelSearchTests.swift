import Foundation
import NamusKitChatsUI
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSearch
import Testing

/// Searching: names at once, messages once the person stops typing, from the index a message indexer keeps.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InboxModelSearchTests {
    let world: World

    init() throws {
        world = try World()
    }

    /// Ana and Ben's conversations with a message each, indexed, and an inbox started on them.
    func started(policy: InboxPolicy = InboxPolicy()) async throws -> (InboxModel, Conversation, Conversation) {
        try await world.addContact(Cast.ana, named: "Ana Gatewood")
        try await world.addContact(Cast.ben, named: "Ben")
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        try await world.receive("Meet at the north gate", in: ana, from: Cast.ana, at: 1, id: "a1")
        try await world.receive("The gate is shut", in: ben, from: Cast.ben, at: 2, id: "b1")
        try await world.receive("Lunch?", in: ben, from: Cast.ben, at: 3, id: "b2")
        try await MessageIndexer(store: world.store, index: world.index).rebuild()
        let inbox = world.inbox(policy: policy)
        await inbox.start()
        return (inbox, ana, ben)
    }

    @Test func namesMatchAtOnceAndMessagesOnceThePersonStopsTyping() async throws {
        let (inbox, ana, ben) = try await started()
        inbox.searchText = "gate"
        #expect(inbox.searchResults.conversations.map(\.id) == [ana.id])
        #expect(inbox.searchResults.conversations.first?.title.highlights == [4..<12])
        #expect(inbox.searchResults.messages.isEmpty)
        #expect(inbox.isSearchingMessages)

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await waitUntil { !inbox.isSearchingMessages }
        #expect(inbox.searchResults.messages.map(\.messageID.rawValue) == ["b1", "a1"])
        #expect(inbox.searchResults.messages.map(\.row.id) == [ben.id, ana.id])
        #expect(inbox.searchResults.messages.first?.snippet.text == "The gate is shut")
    }

    @Test func typingAgainSearchesOnlyForTheLatestText() async throws {
        let (inbox, _, ben) = try await started()
        inbox.searchText = "gat"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(200))
        inbox.searchText = "lunch"
        world.clock.advance(by: .milliseconds(100))
        #expect(inbox.searchResults.messages.isEmpty, "The first search was cancelled before it ran")

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await waitUntil { !inbox.isSearchingMessages }
        #expect(inbox.searchResults.messages.map(\.messageID.rawValue) == ["b2"])
        #expect(inbox.searchResults.messages.first?.row.id == ben.id)
    }

    @Test func clearingTheTextEndsTheSearch() async throws {
        let (inbox, _, _) = try await started()
        inbox.searchText = "gate"
        inbox.searchText = "  "
        #expect(inbox.searchResults.isEmpty)
        #expect(!inbox.isSearchingMessages)
        world.clock.advance(by: .seconds(1))
        #expect(inbox.searchResults.isEmpty)
    }

    @Test func requestsAreNeverFound() async throws {
        let (inbox, _, _) = try await started()
        let stranger = try await world.direct(with: Cast.cleo, isRequest: true)
        try await world.receive("Open the gate", in: stranger, from: Cast.cleo, at: 9, id: "c1")
        try await MessageIndexer(store: world.store, index: world.index).rebuild()
        await waitUntil { inbox.rows(matching: .requests).count == 1 }

        inbox.searchText = "gate"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await waitUntil { !inbox.isSearchingMessages }
        #expect(!inbox.searchResults.messages.contains { $0.row.id == stranger.id })
        #expect(inbox.searchResults.messages.count == 2)
    }

    @Test func archivedConversationsAreFound() async throws {
        let (inbox, ana, _) = try await started()
        try await inbox.archive(ana.id)
        inbox.searchText = "gatewood"
        #expect(inbox.searchResults.conversations.map(\.id) == [ana.id])
        #expect(inbox.searchResults.conversations.first?.row.isArchived == true)
    }

    @Test func matchesFollowTheirRows() async throws {
        let (inbox, ana, _) = try await started()
        inbox.searchText = "gate"
        try await inbox.pin(ana.id)
        #expect(inbox.searchResults.conversations.first?.row.summary.isPinned == true)
    }

    @Test func withoutAnIndexOnlyNamesAreFound() async throws {
        try await world.addContact(Cast.ana, named: "Ana Gatewood")
        try await world.direct(with: Cast.ana)
        let inbox = world.inbox(withIndex: false)
        await inbox.start()
        inbox.searchText = "gate"
        #expect(inbox.searchResults.conversations.count == 1)
        #expect(!inbox.isSearchingMessages)
    }

    @Test func aPolicyOfNoMessageResultsSearchesNoMessages() async throws {
        let (inbox, _, _) = try await started(policy: InboxPolicy(maximumMessageResults: 0))
        inbox.searchText = "gate"
        #expect(!inbox.isSearchingMessages)
        #expect(inbox.searchResults.messages.isEmpty)
    }

    @Test func theNewestMessagesComeFirstUpToThePolicysLimit() async throws {
        let (inbox, _, _) = try await started(policy: InboxPolicy(maximumMessageResults: 1))
        inbox.searchText = "gate"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await waitUntil { !inbox.isSearchingMessages }
        #expect(inbox.searchResults.messages.map(\.messageID.rawValue) == ["b1"])
    }
}
