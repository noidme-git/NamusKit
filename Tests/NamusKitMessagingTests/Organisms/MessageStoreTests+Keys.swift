import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Message keys

extension MessageStoreTests {
    @Test func loadByKeyIsExact() async throws {
        let (store, chat) = try await storeWithChat()
        let team = Conversation(group: "team")
        try await store.save(team)
        let other = Identity().fingerprint
        let anas = storedMessage("Ana's", id: "x", in: chat.id, author: ana.fingerprint, sentAt: 1)
        let anasInTheTeam = storedMessage("Ana's in the team", id: "x", in: team.id, author: ana.fingerprint, sentAt: 2)
        let anothers = storedMessage("Another's in the team", id: "x", in: team.id, author: other, sentAt: 3)
        for message in [anas, anasInTheTeam, anothers] {
            #expect(try await store.add(message) != nil)
        }

        #expect(try await store.loadMessage(anas.key)?.body.text == "Ana's")
        #expect(try await store.loadMessage(anasInTheTeam.key)?.body.text == "Ana's in the team")
        #expect(try await store.loadMessage(anothers.key)?.body.text == "Another's in the team")
        // A key that names no message finds none, though others use its ID.
        #expect(try await store.loadMessage(Message.ID("x").key(in: chat.id, by: other)) == nil)
    }

    @Test func quotedIDsStayInTheirConversation() async throws {
        let (store, chat) = try await storeWithChat()
        let team = Conversation(group: "team")
        try await store.save(team)
        let quoted = storedMessage("In the team", id: "q", in: team.id, author: ana.fingerprint)
        try await store.add(quoted)

        // A reply in the chat quoting this ID finds nothing: the message is in another conversation.
        #expect(try await store.loadMessages([quoted.id], in: chat.id).isEmpty)
        #expect(try await store.loadMessages([quoted.id, Message.ID("missing")], in: team.id) == [quoted])
    }

    @Test func markReadThroughAKeyStopsAtThatMessage() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let team = Conversation(group: "team")
        try await store.save(team)
        let other = Identity().fingerprint
        let anas = storedMessage("Ana's", id: "x", in: team.id, author: ana.fingerprint, sentAt: 1)
        let between = storedMessage("Between", in: team.id, author: other, sentAt: 2)
        let reused = storedMessage("Another's, with Ana's ID", id: "x", in: team.id, author: other, sentAt: 3)
        for message in [anas, between, reused] {
            try await store.add(message)
        }

        let read = try await store.markRead(through: anas.key)

        #expect(read.map(\.body.text) == ["Ana's"])
        #expect(try await store.unreadCount(in: team.id) == 2)
    }

    @Test func removalsPublishKeys() async throws {
        let (store, chat) = try await storeWithChat()
        let theirs = storedMessage("Theirs", id: "x", in: chat.id, author: ana.fingerprint, sentAt: 1)
        let mine = storedMessage("Mine", id: "x", in: chat.id, author: Identity().fingerprint, direction: .outgoing)
        try await store.add(theirs)
        try await store.add(mine)
        var updates = await store.updates().makeAsyncIterator()

        try await store.removeMessage(theirs.key)

        #expect(try await updates.expectNext() == .messagesRemoved([theirs.key], from: chat.id))
        #expect(try await store.loadMessage(theirs.key) == nil)
        #expect(try await store.loadMessage(mine.key)?.body.text == "Mine")
    }
}
