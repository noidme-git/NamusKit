import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Changing a conversation in one step

extension MessageStoreTests {
    @Test func changesMadeAtOnceToAConversationAllStay() async throws {
        let (store, chat) = try await storeWithChat()

        // Each change reads the conversation as the one before it left it, so none is lost to another's save.
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<20 {
                group.addTask {
                    try await store.updateConversation(chat.id) { $0.title = ($0.title ?? "") + "a" }
                }
            }
            try await group.waitForAll()
        }

        #expect(try await store.loadConversation(chat.id)?.title == String(repeating: "a", count: 20))
    }

    @Test func aChangeIsSavedAndReportedOnceAndWhatItReturnsComesBack() async throws {
        let (store, chat) = try await storeWithChat()
        var updates = await store.updates(in: chat.id).makeAsyncIterator()

        let wasArchived = try await store.updateConversation(chat.id) { $0.isArchived }
        let archived = try await store.updateConversation(chat.id) { conversation in
            conversation.isArchived = true
            return conversation
        }

        #expect(wasArchived == false)
        #expect(archived.isArchived)
        // The change that changed nothing saved nothing, so the first word is of the archiving.
        #expect(try await updates.expectNext() == .conversationSaved(archived))
        #expect(try await store.loadConversation(chat.id) == archived)
    }

    @Test func aChangeThatLeavesAConversationIllFormedOrFindsNoneIsRefused() async throws {
        let (store, _) = try await storeWithChat()
        let group = Conversation(group: "team")
        try await store.save(group)

        await #expect(throws: MessagingError.invalidConversation) {
            try await store.updateConversation(group.id) { $0.isRequest = true }
        }
        await #expect(throws: MessagingError.conversationNotFound) {
            try await store.updateConversation(.group("missing")) { $0.isArchived = true }
        }
        #expect(try await store.loadConversation(group.id) == group)
    }
}

// MARK: A person's conversations

extension MessageStoreTests {
    @Test func loadConversationsWithPersonOnlyTheirs() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)
        let other = Identity().publicIdentity
        let order = Conversation.Subject("order:7")
        // Their conversation, then those about a subject by its bytes: ";" sorts just past the subjects' separator.
        let theirs = [
            Conversation(with: ana),
            Conversation(with: ana, about: Conversation.Subject(";")),
            Conversation(with: ana, about: order)
        ]
        let others = [Conversation(with: other), Conversation(with: other, about: order), Conversation(group: "team")]
        for conversation in (others + theirs).shuffled() {
            try await store.save(conversation)
        }

        #expect(try await store.loadConversations(with: ana.fingerprint) == theirs)
        #expect(try await store.loadConversations(with: Identity().fingerprint).isEmpty)
    }
}
