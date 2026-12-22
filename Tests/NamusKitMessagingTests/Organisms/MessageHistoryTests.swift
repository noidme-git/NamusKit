import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

/// A store's history: pages by date, unread counts, marking read and retention.
@Suite(.timeLimit(.minutes(1)))
struct MessageHistoryTests {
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

    // MARK: Paging

    /// A chat holding messages "0" to "9", one a second, with "4" and "5" sent at the same moment, which arrived
    /// together after the last was sent.
    private func storeWithHistory() async throws -> (MessageStore, Conversation.ID) {
        let (store, chat) = try await storeWithChat()
        now.advance(by: 10)
        for index in 0..<10 {
            let second = index == 5 ? 4.0 : Double(index)
            let text = "\(index)"
            try await store.add(storedMessage(text, id: text, in: chat.id, author: ana.fingerprint, sentAt: second))
        }
        return (store, chat.id)
    }

    @Test func theLatestPageComesOldestFirst() async throws {
        let (store, id) = try await storeWithHistory()

        #expect(try await store.loadMessages(in: id, limit: 3).map(\.body.text) == ["7", "8", "9"])
        #expect(try await store.loadMessages(in: id, limit: 0).isEmpty)
    }

    @Test func pagesBeforeAMessageReachTheStartWithoutSkippingTies() async throws {
        let (store, id) = try await storeWithHistory()
        var pages: [[String]] = []
        var page = try await store.loadMessages(in: id, limit: 3)
        while !page.isEmpty {
            pages.append(page.map(\.body.text))
            page = try await store.loadMessages(in: id, before: page.first?.key, limit: 3)
        }

        #expect(pages == [["7", "8", "9"], ["4", "5", "6"], ["1", "2", "3"], ["0"]])
    }

    @Test func pagesAfterAMessageReachTheEndWithoutSkippingTies() async throws {
        let (store, id) = try await storeWithHistory()
        func key(_ text: String) -> Message.Key {
            Message.ID(text).key(in: id, by: ana.fingerprint)
        }

        #expect(try await store.loadMessages(in: id, after: key("3"), limit: 3).map(\.body.text) == ["4", "5", "6"])
        #expect(try await store.loadMessages(in: id, after: key("4"), limit: 2).map(\.body.text) == ["5", "6"])
        #expect(try await store.loadMessages(in: id, after: key("9"), limit: 2).isEmpty)
    }

    @Test func aPageFromADateStartsAtTheFirstMessageFiledThen() async throws {
        let (store, id) = try await storeWithHistory()

        #expect(try await store.loadMessages(in: id, since: at(4), limit: 3).map(\.body.text) == ["4", "5", "6"])
        #expect(try await store.loadMessages(in: id, since: .distantPast, limit: 2).map(\.body.text) == ["0", "1"])
    }

    @Test func aPageAroundAMessageOfAnotherConversationOrAnotherAuthorIsRefused() async throws {
        let (store, id) = try await storeWithHistory()
        let other = Conversation(with: ben)
        try await store.save(other)
        let three = Message.ID("3").key(in: id, by: ana.fingerprint)
        let missing = Message.ID("missing").key(in: id, by: ana.fingerprint)

        await #expect(throws: MessagingError.messageNotFound) {
            try await store.loadMessages(in: other.id, before: three, limit: 3)
        }
        await #expect(throws: MessagingError.messageNotFound) {
            try await store.loadMessages(in: id, before: Message.ID("3").key(in: id, by: ben.fingerprint), limit: 3)
        }
        await #expect(throws: MessagingError.messageNotFound) {
            try await store.loadMessages(in: id, after: missing, limit: 3)
        }
    }

    // MARK: Unread

    @Test func onlyIncomingMessagesNotReadOrDeletedAreUnread() async throws {
        let (store, chat) = try await storeWithChat()
        try await store.add(storedMessage("in", in: chat.id, author: ana.fingerprint))
        try await store.add(storedMessage("read", in: chat.id, author: ana.fingerprint, isRead: true))
        try await store.add(storedMessage("out", in: chat.id, author: me, direction: .outgoing))
        var deleted = storedMessage("gone", in: chat.id, author: ana.fingerprint)
        deleted.isDeleted = true
        try await store.add(deleted)

        #expect(try await store.unreadCount(in: chat.id) == 1)
    }

    @Test func theTotalUnreadCountCanLeaveOutMutedConversations() async throws {
        let (store, chat) = try await storeWithChat()
        let muted = Conversation(with: ben, isMuted: true)
        try await store.save(muted)
        try await store.add(storedMessage("1", in: chat.id, author: ana.fingerprint))
        try await store.add(storedMessage("2", in: muted.id, author: ben.fingerprint))
        try await store.add(storedMessage("3", in: muted.id, author: ben.fingerprint))

        #expect(try await store.unreadCount() == 3)
        #expect(try await store.unreadCount(includingMuted: false) == 1)
    }

    @Test func markingReadThroughAMessageMarksThoseUpToItOnce() async throws {
        let (store, id) = try await storeWithHistory()

        let first = try await store.markRead(through: Message.ID("4").key(in: id, by: ana.fingerprint))
        #expect(first.map(\.id.rawValue) == ["0", "1", "2", "3", "4"])
        #expect(first.allSatisfy { $0.isRead })
        #expect(try await store.unreadCount(in: id) == 5)

        let second = try await store.markRead(through: Message.ID("5").key(in: id, by: ana.fingerprint))
        #expect(second.map(\.id.rawValue) == ["5"])

        let again = try await store.markRead(through: Message.ID("5").key(in: id, by: ana.fingerprint))
        #expect(again.isEmpty)
    }

    @Test func markingReadLeavesOutgoingMessagesAndOtherConversationsAlone() async throws {
        let (store, chat) = try await storeWithChat()
        let other = Conversation(with: ben)
        try await store.save(other)
        try await store.add(storedMessage("mine", id: "mine", in: chat.id, author: me, direction: .outgoing, sentAt: 1))
        try await store.add(storedMessage("theirs", id: "theirs", in: chat.id, author: ana.fingerprint, sentAt: 2))
        try await store.add(storedMessage("elsewhere", in: other.id, author: ben.fingerprint, sentAt: 1))

        let read = try await store.markRead(through: Message.ID("theirs").key(in: chat.id, by: ana.fingerprint))

        #expect(read.map(\.id.rawValue) == ["theirs"])
        #expect(try await store.unreadCount(in: other.id) == 1)
    }

    @Test func markingReadReportsTheMessagesItChanged() async throws {
        let (store, id) = try await storeWithHistory()
        var updates = await store.updates(in: id).makeAsyncIterator()

        let read = try await store.markRead(through: Message.ID("1").key(in: id, by: ana.fingerprint))

        #expect(try await updates.expectNext() == .messagesSaved(read, in: id))
    }

    // MARK: Retention

    @Test func messagesTakenInBeforeADateAreRemovedAndReportedPerConversation() async throws {
        let (store, chat) = try await storeWithChat()
        let other = Conversation(with: ben)
        try await store.save(other)
        try await store.add(storedMessage("old", id: "old", in: chat.id, author: ana.fingerprint, sentAt: 0))
        try await store.add(storedMessage("old2", id: "old2", in: other.id, author: ben.fingerprint, sentAt: 0))
        now.advance(by: 100)
        try await store.add(storedMessage("new", id: "new", in: chat.id, author: ana.fingerprint, sentAt: 100))
        var updates = await store.updates().makeAsyncIterator()

        let removed = try await store.removeMessages(before: at(50))

        #expect(removed == 2)
        let changes = [try await updates.expectNext(), try await updates.expectNext()]
        #expect(Set(changes) == [
            .messagesRemoved([Message.ID("old").key(in: chat.id, by: ana.fingerprint)], from: chat.id),
            .messagesRemoved([Message.ID("old2").key(in: other.id, by: ben.fingerprint)], from: other.id)
        ])
        #expect(try await store.loadMessages(in: chat.id, limit: 10).map(\.id.rawValue) == ["new"])
    }

    @Test func retentionCanApplyToOneConversation() async throws {
        let (store, chat) = try await storeWithChat()
        let other = Conversation(with: ben)
        try await store.save(other)
        try await store.add(storedMessage("a", in: chat.id, author: ana.fingerprint, sentAt: 0))
        try await store.add(storedMessage("b", in: other.id, author: ben.fingerprint, sentAt: 0))

        #expect(try await store.removeMessages(before: at(1), in: other.id) == 1)
        #expect(try await store.loadMessages(in: chat.id, limit: 10).count == 1)
        #expect(try await store.removeMessages(before: at(-10)) == 0)
    }

    @Test func removingEverythingEmptiesTheStoreAndSaysSo() async throws {
        let (store, chat) = try await storeWithChat()
        try await store.add(storedMessage("a", in: chat.id, author: ana.fingerprint))
        var updates = await store.updates(in: chat.id).makeAsyncIterator()

        try await store.removeAll()

        #expect(try await updates.expectNext() == .allRemoved)
        #expect(try await store.loadSummaries().isEmpty)
    }

    @Test func theStoreAddsAWipeStep() async throws {
        let (store, chat) = try await storeWithChat()
        var registry = Registry()
        store.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)

        #expect(steps.count == 1)
        #expect(steps.first?.phase == .erase)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
        #expect(report.isComplete)
        #expect(try await store.loadConversation(chat.id) == nil)
    }
}
