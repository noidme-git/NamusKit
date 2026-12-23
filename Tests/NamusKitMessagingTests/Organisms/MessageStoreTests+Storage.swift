import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Storage

extension MessageStoreTests {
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

        // It arrives as it's sent, so the store files it by the dates it holds already.
        now.advance(by: 1)
        try await store.add(message)

        #expect(try await store.loadMessage(message.key) == message)
        #expect(try await store.loadMessage(Message.ID("before").key(in: chat.id, by: ana.fingerprint)) == nil)
    }

    @Test func idsThatDifferOnlyAfterANULCharacterAreTwoMessages() async throws {
        let (store, chat) = try await storeWithChat()
        let first = storedMessage("First", id: "same\u{0}1", in: chat.id, author: ana.fingerprint)
        let second = storedMessage("Second", id: "same\u{0}2", in: chat.id, author: ana.fingerprint)

        #expect(try await store.add(first) != nil)
        #expect(try await store.add(second) != nil)
        #expect(try await store.loadMessage(first.key)?.body.text == "First")
        #expect(try await store.loadMessage(second.key)?.body.text == "Second")
    }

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

        #expect(try await reopened.loadMessage(message.key) == message)
        #expect(try await reopened.loadConversation(chat.id) == chat)
    }

    @Test func partSurvivesStore() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "messages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "messages.sqlite")
        let chat = Conversation(with: ana)
        let part = Message.Part.offer(version: 3, 0, 7, 255)
        var message = storedMessage("Offered 500", in: chat.id, author: ana.fingerprint)
        message.body.part = part
        do {
            let store = try MessageStore(location: .file(url), now: now.closure)
            try await store.save(chat)
            try await store.add(message)
        }

        let reopened = try MessageStore(location: .file(url), now: now.closure)

        #expect(try await reopened.loadMessage(message.key) == message)
        #expect(try await reopened.loadMessages(in: chat.id, limit: 10).map(\.body.part) == [part])
        #expect(try await reopened.loadSummaries().first?.lastMessage?.body.part == part)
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
