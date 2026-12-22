import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync
import Testing
@testable import NamusKitMessaging

@Suite(.timeLimit(.minutes(1)))
struct MessageStoreTests {
    /// The stores' clock, so whether a message is too old to add never hangs on the day the tests run.
    private let now = TestNow()
    private let me = Identity().fingerprint
    private let ana = Identity().publicIdentity
    private let ben = Identity().publicIdentity

    private func storeWithChat() async throws -> (MessageStore, Conversation) {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let chat = Conversation(with: ana)
        try await store.save(chat)
        return (store, chat)
    }

    // MARK: Conversations

    @Test func aConversationReadsBackWithEverythingItHolds() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let group = Conversation(
            group: "team", participants: [ana, ben], title: "Team", isMuted: true, isArchived: true
        )

        try await store.save(group)

        #expect(try await store.loadConversation(group.id) == group)
        #expect(try await store.loadConversation(.group("other")) == nil)
    }

    @Test func savingAConversationAgainChangesIt() async throws {
        let (store, chat) = try await storeWithChat()
        var changed = chat
        changed.title = "Ana"
        changed.isMuted = true

        try await store.save(changed)

        #expect(try await store.loadConversation(chat.id) == changed)
    }

    @Test func aConversationThatIsNotWellFormedIsRefused() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        var chat = Conversation(with: ana)
        chat.participants = [ben]

        await #expect(throws: MessagingError.invalidConversation) { try await store.save(chat) }
    }

    @Test func removingAConversationRemovesItsMessagesAndReportsThem() async throws {
        let (store, chat) = try await storeWithChat()
        let first = storedMessage("1", in: chat.id, author: ana.fingerprint, sentAt: 1)
        let second = storedMessage("2", in: chat.id, author: ana.fingerprint, sentAt: 2)
        try await store.add(first)
        try await store.add(second)
        var updates = await store.updates().makeAsyncIterator()

        try await store.removeConversation(chat.id)

        #expect(try await updates.expectNext() == .messagesRemoved([first.id, second.id], from: chat.id))
        #expect(try await updates.expectNext() == .conversationRemoved(chat.id))
        #expect(try await store.loadConversation(chat.id) == nil)
        #expect(try await store.loadMessage(first.id) == nil)
    }

    // MARK: Messages

    @Test func aMessageReadsBackWithEverythingItHolds() async throws {
        let (store, chat) = try await storeWithChat()
        let message = Message(
            id: Message.ID("m1"),
            conversationID: chat.id,
            author: me,
            direction: .outgoing,
            sentDate: at(10.25),
            body: Message.Body(text: "Look", attachments: [
                Attachment(reference: "blob:1", contentType: "image/png", byteCount: 42, name: "a.png"),
                Attachment(reference: "blob:2", contentType: "video/mp4")
            ]),
            inReplyTo: Message.ID("m0"),
            editDate: at(20),
            reactions: [Reaction(author: ana.fingerprint, emoji: "❤️", date: at(30))],
            deliveryStates: [ana.fingerprint: .failed(.refused)]
        )

        try await store.add(message)

        #expect(try await store.loadMessage(message.id) == message)
    }

    @Test func aCopyOfAMessageIsNotAddedTwice() async throws {
        let (store, chat) = try await storeWithChat()
        let message = storedMessage("Hi", id: "same", in: chat.id, author: ana.fingerprint)

        #expect(try await store.add(message))
        var copy = message
        copy.body.text = "Changed"
        #expect(try await !store.add(copy))
        #expect(try await store.loadMessage(message.id)?.body.text == "Hi")
    }

    @Test func aMessageSentBeforeTheStoreRemembersRemovalsIsNotAdded() async throws {
        let (store, chat) = try await storeWithChat()
        now.advance(by: MessageStore.removalMemory + 60)
        let old = storedMessage("Older than any removal the store remembers", in: chat.id, author: ana.fingerprint)
        let recent = storedMessage("Recent", in: chat.id, author: ana.fingerprint, sentAt: MessageStore.removalMemory)

        #expect(try await !store.add(old))
        #expect(try await store.add(recent))
        #expect(try await store.loadMessages(in: chat.id, limit: 10).map(\.body.text) == ["Recent"])
    }

    @Test func textAndIDsWithANULCharacterReadBackWhole() async throws {
        let (store, chat) = try await storeWithChat()
        let message = Message(
            id: Message.ID("before\u{0}after"),
            conversationID: chat.id,
            author: ana.fingerprint,
            direction: .incoming,
            sentDate: at(1),
            body: Message.Body(text: "seen\u{0}hidden"),
            inReplyTo: Message.ID("reply\u{0}to")
        )

        try await store.add(message)

        #expect(try await store.loadMessage(message.id) == message)
        #expect(try await store.loadMessage(Message.ID("before")) == nil)
    }

    @Test func idsThatDifferOnlyAfterANULCharacterAreTwoMessages() async throws {
        let (store, chat) = try await storeWithChat()
        let first = storedMessage("First", id: "same\u{0}1", in: chat.id, author: ana.fingerprint)
        let second = storedMessage("Second", id: "same\u{0}2", in: chat.id, author: ana.fingerprint)

        #expect(try await store.add(first))
        #expect(try await store.add(second))
        #expect(try await store.loadMessage(first.id)?.body.text == "First")
        #expect(try await store.loadMessage(second.id)?.body.text == "Second")
    }

    @Test func aMessageNeedsItsConversation() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let message = storedMessage("Hi", in: .direct(ana.fingerprint), author: ana.fingerprint)

        await #expect(throws: MessagingError.conversationNotFound) { try await store.add(message) }
        await #expect(throws: MessagingError.conversationNotFound) { try await store.save(message) }
    }

    @Test func savingAMessageReplacesItAndKeepsItsPlace() async throws {
        let (store, chat) = try await storeWithChat()
        let first = storedMessage("1", id: "a", in: chat.id, author: ana.fingerprint)
        let second = storedMessage("2", id: "b", in: chat.id, author: ana.fingerprint)
        try await store.add(first)
        try await store.add(second)
        var edited = first
        edited.body.text = "1, edited"

        try await store.save(edited)

        #expect(try await store.loadMessages(in: chat.id, limit: 10).map(\.body.text) == ["1, edited", "2"])
    }

    @Test func removingAMessageReportsIt() async throws {
        let (store, chat) = try await storeWithChat()
        let message = storedMessage("Hi", in: chat.id, author: ana.fingerprint)
        try await store.add(message)
        var updates = await store.updates().makeAsyncIterator()

        try await store.removeMessage(message.id)
        try await store.removeMessage(message.id)

        #expect(try await updates.expectNext() == .messagesRemoved([message.id], from: chat.id))
        #expect(try await store.loadMessage(message.id) == nil)
    }

    @Test func messagesByIDComeInHistoryOrderWithoutThoseMissing() async throws {
        let (store, chat) = try await storeWithChat()
        for (id, second) in [("a", 3.0), ("b", 1.0), ("c", 2.0)] {
            try await store.add(storedMessage(id, id: id, in: chat.id, author: ana.fingerprint, sentAt: second))
        }

        let ids = ["a", "missing", "b", "a"].map { Message.ID($0) }
        let found = try await store.loadMessages(ids)

        #expect(found.map(\.id.rawValue) == ["b", "a"])
    }

    // MARK: Summaries

    @Test func summariesComeMostRecentlyActiveFirstWithUnreadCounts() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let quiet = Conversation(with: ana)
        let busy = Conversation(with: ben)
        let empty = Conversation(group: "empty", participants: [])
        try await store.save(quiet)
        try await store.save(busy)
        try await store.save(empty)
        try await store.add(storedMessage("old", in: quiet.id, author: ana.fingerprint, sentAt: 1))
        try await store.add(storedMessage("first", in: busy.id, author: ben.fingerprint, sentAt: 2))
        try await store.add(storedMessage("latest", in: busy.id, author: ben.fingerprint, sentAt: 3))

        let summaries = try await store.loadSummaries()

        #expect(summaries.map(\.id) == [busy.id, quiet.id, empty.id])
        #expect(summaries.map(\.lastMessage?.body.text) == ["latest", "old", nil])
        #expect(summaries.map(\.unreadCount) == [2, 1, 0])
    }

    @Test func archivedConversationsCanBeLeftOut() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let archived = Conversation(with: ana, isArchived: true)
        let shown = Conversation(with: ben)
        try await store.save(archived)
        try await store.save(shown)

        #expect(try await store.loadSummaries(includingArchived: false).map(\.id) == [shown.id])
        #expect(Set(try await store.loadSummaries().map(\.id)) == [shown.id, archived.id])
    }

    @Test func summaryUpdatesStartWithTheListAndFollowChanges() async throws {
        let (store, chat) = try await storeWithChat()
        var summaries = await store.summaryUpdates().makeAsyncIterator()

        #expect(try await summaries.expectNext().map(\.unreadCount) == [0])

        try await store.add(storedMessage("Hi", in: chat.id, author: ana.fingerprint))
        #expect(try await summaries.expectNext().first?.lastMessage?.body.text == "Hi")
    }

    // MARK: Updates

    @Test func updatesOfAConversationLeaveOutOtherConversations() async throws {
        let (store, chat) = try await storeWithChat()
        let other = Conversation(with: ben)
        var updates = await store.updates(in: chat.id).makeAsyncIterator()

        try await store.save(other)
        try await store.add(storedMessage("elsewhere", in: other.id, author: ben.fingerprint))
        let message = storedMessage("here", in: chat.id, author: ana.fingerprint)
        try await store.add(message)

        #expect(try await updates.expectNext() == .messagesSaved([message], in: chat.id))
    }

    @Test func aCopyThatIsNotAddedIsNotReported() async throws {
        let (store, chat) = try await storeWithChat()
        let message = storedMessage("Hi", in: chat.id, author: ana.fingerprint)
        try await store.add(message)
        var updates = await store.updates().makeAsyncIterator()

        try await store.add(message)
        let marker = Conversation(with: ben)
        try await store.save(marker)

        #expect(try await updates.expectNext() == .conversationSaved(marker))
    }

    // MARK: Identity

    @Test func twoAuthorsCanUseOneIDWithoutReplacingEachOther() async throws {
        let (store, chat) = try await storeWithChat()
        let theirs = storedMessage("Theirs", id: "x", in: chat.id, author: ana.fingerprint, sentAt: 1)
        let mine = storedMessage("Mine", id: "x", in: chat.id, author: me, direction: .outgoing, sentAt: 2)

        #expect(try await store.add(theirs))
        #expect(try await store.add(mine))
        #expect(try await !store.add(theirs))

        #expect(try await store.loadMessages(in: chat.id, limit: 10).map(\.body.text) == ["Theirs", "Mine"])
        // An ID alone means this device's own message.
        #expect(try await store.loadMessage(Message.ID("x"))?.body.text == "Mine")
    }

    @Test func oneReceiptsMessagesAreSavedTogether() async throws {
        let (store, chat) = try await storeWithChat()
        let ids = ["a", "b", "c"]
        for (offset, id) in ids.enumerated() {
            var message = storedMessage(
                id, id: id, in: chat.id, author: me, direction: .outgoing, sentAt: Double(offset)
            )
            message.deliveryStates = [ana.fingerprint: .accepted]
            try await store.add(message)
        }
        var updates = await store.updates().makeAsyncIterator()

        let changed = try await store.mergeDeliveryState(
            .delivered, for: ana.fingerprint, of: ids.map { Message.ID($0) } + [Message.ID("missing")], by: me
        )

        #expect(changed.map(\.id.rawValue) == ids)
        guard case .messagesSaved(let saved, in: chat.id) = try await updates.expectNext() else {
            Issue.record("Expected one change for the receipt")
            return
        }
        #expect(saved.map(\.deliveryState) == [.delivered, .delivered, .delivered])
    }

    @Test func aTakeBackIsKeptWithTheMessage() async throws {
        let (store, chat) = try await storeWithChat()
        var message = storedMessage("Hi", in: chat.id, author: ana.fingerprint)
        let tookBack = message.setReaction(nil, by: me, at: at(40))
        #expect(tookBack)
        try await store.add(message)

        var loaded = try #require(try await store.loadMessage(message.id))
        #expect(loaded.reactions.isEmpty)
        let olderCounted = loaded.setReaction("👍", by: me, at: at(30))
        let newerCounted = loaded.setReaction("👍", by: me, at: at(50))
        #expect(!olderCounted)
        #expect(newerCounted)
    }

    @Test func summariesListTheLatestMessageAndUnreadCountOfEachConversation() async throws {
        let (store, chat) = try await storeWithChat()
        let quiet = Conversation(with: ben)
        try await store.save(quiet)
        let group = Conversation(group: "team", participants: [ana, ben])
        try await store.save(group)
        try await store.add(storedMessage("first", in: chat.id, author: ana.fingerprint, sentAt: 1))
        try await store.add(storedMessage("later", in: chat.id, author: ana.fingerprint, sentAt: 5))
        try await store.add(storedMessage("team", in: group.id, author: ben.fingerprint, sentAt: 3, isRead: true))

        let summaries = try await store.loadSummaries()

        #expect(summaries.map(\.id) == [chat.id, group.id, quiet.id])
        #expect(summaries.map { $0.lastMessage?.body.text } == ["later", "team", nil])
        #expect(summaries.map(\.unreadCount) == [2, 0, 0])
    }

    // MARK: Files

    @Test func aStoreInAFileKeepsItsHistoryWhenOpenedAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "messages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "messages.sqlite")
        let chat = Conversation(with: ana)
        let message = storedMessage("Kept", in: chat.id, author: ana.fingerprint)
        do {
            let store = try MessageStore(location: .file(url), now: now.closure)
            try await store.save(chat)
            try await store.add(message)
        }

        let reopened = try MessageStore(location: .file(url), now: now.closure)

        #expect(try await reopened.loadMessage(message.id) == message)
        #expect(try await reopened.loadConversation(chat.id) == chat)
    }

    @Test func aStoreInAFileWaitsForAnotherConnectionsWrite() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "messages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // Such as an app extension's store on the same file: SQLite waits this long for its lock, not failing at once.
        let store = try MessageStore(location: .file(directory.appending(path: "messages.sqlite")), now: now.closure)

        #expect(try await store.busyTimeoutMilliseconds() == 2_000)
    }
}
