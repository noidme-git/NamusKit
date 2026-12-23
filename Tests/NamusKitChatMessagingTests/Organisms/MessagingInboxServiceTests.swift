import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitMessaging
import NamusKitNotifications
import Testing
@testable import NamusKitChatMessaging

/// The inbox's service over NamusKitMessaging's own messenger and store, in memory: the store's list reads as
/// summaries of records, and what the inbox does reaches the store.
@Suite(.timeLimit(.minutes(1)))
struct MessagingInboxServiceTests {
    let chats: Chats
    let service: MessagingInboxService

    init() throws {
        chats = try Chats(groups: MemoryGroupMembership())
        let mutes = MuteList(store: InMemoryFileStore(), now: chats.now.closure)
        service = MessagingInboxService(
            store: chats.store,
            messenger: chats.messenger,
            mutes: mutes,
            offerKind: Message.Offer.defaultKind
        )
    }

    @Test("The store's list reads as summaries: each conversation's record, last message and unread count")
    func mapsSummaries() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let yak = try await chats.conversation(with: Cast.yak)
        try await chats.store.save(Conversation(group: "team", title: "Team"))
        try await chats.receive("Early", in: yak.id, from: Cast.yak, id: "y", at: 1, isRead: true)
        let latest = try await chats.receive("Late", in: zebra.id, from: Cast.zebra, id: "z", at: 2)
        try await chats.store.updateConversation(yak.id) { $0.isArchived = true }

        let summaries = try await service.loadSummaries()
        #expect(summaries.map(\.id) == [
            ConversationRecord.ID(zebra.id), ConversationRecord.ID(yak.id), ConversationRecord.ID(.group("team"))
        ])
        let first = try #require(summaries.first)
        #expect(first.conversation.kind == .direct)
        #expect(first.conversation.person == Cast.person(Cast.zebra))
        #expect(first.lastMessage?.key == MessageRecord.Key(latest.key))
        #expect(first.unreadCount == 1)
        #expect(summaries[1].conversation.isArchived)
        #expect(summaries[2].conversation.kind == .group)
        #expect(summaries[2].conversation.title == "Team")
        #expect(summaries[2].conversation.person == nil)
    }

    @Test("Archiving, marking read and removing reach the store")
    func actionsReachTheStore() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let id = ConversationRecord.ID(zebra.id)
        let message = try await chats.receive("Hi", in: zebra.id, from: Cast.zebra, id: "m", at: 1)

        try await service.setArchived(true, for: id)
        #expect(try await chats.store.loadConversation(zebra.id)?.isArchived == true)

        let read = try await service.markRead(through: MessageRecord.Key(message.key))
        #expect(read.map(\.key) == [MessageRecord.Key(message.key)])
        #expect(try await chats.store.unreadCount(in: zebra.id) == 0)

        try await service.removeConversation(id)
        #expect(try await chats.store.loadConversation(zebra.id) == nil)
    }

    @Test("A page and the quoted messages are read from the conversation as records")
    func loadsMessages() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let id = ConversationRecord.ID(zebra.id)
        try await chats.receive("One", in: zebra.id, from: Cast.zebra, id: "a", at: 1)
        try await chats.receive("Two", in: zebra.id, from: Cast.zebra, id: "b", at: 2)

        #expect(try await service.loadMessages(in: id, limit: 1).map(\.body.text) == ["Two"])
        #expect(try await service.loadMessages([recordID("a")], in: id).map(\.body.text) == ["One"])
    }
}
