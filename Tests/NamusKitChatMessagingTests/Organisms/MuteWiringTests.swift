import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitMessaging
import NamusKitNotifications
import Testing
@testable import NamusKitChatMessaging

/// The inbox's mutes in the app's `MuteList`: a conversation's under its record's identifier, a person's under their
/// `PersonID`, which covers their threads about a subject and never a group's, and the list reported again as they
/// change.
@Suite(.timeLimit(.minutes(1)))
struct MuteWiringTests {
    let chats: Chats
    let mutes: MuteList
    let service: MessagingInboxService

    init() throws {
        chats = try Chats(groups: MemoryGroupMembership(), filing: .perSubject)
        mutes = MuteList(store: InMemoryFileStore(), now: chats.now.closure)
        service = MessagingInboxService(
            store: chats.store,
            messenger: chats.messenger,
            mutes: mutes,
            offerKind: Message.Offer.defaultKind
        )
    }

    /// The summary of `id` in the service's list now.
    func summary(_ id: Conversation.ID) async throws -> ConversationRecord.Summary {
        try #require(try await service.loadSummaries().first { $0.id == ConversationRecord.ID(id) })
    }

    @Test("A conversation's mute is kept under its record's identifier, and shows on its summary")
    func conversationMuteByRecordID() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let id = ConversationRecord.ID(zebra.id)

        let end = try await service.mute(id, for: .eightHours)
        #expect(end == at(8 * 60 * 60))
        #expect(mutes.muteEnd(for: id.rawValue) == end)
        #expect(try await summary(zebra.id).muteEnd == end)
        #expect(try await summary(zebra.id).personMuteEnd == nil)

        try await service.unmute(id)
        #expect(mutes.isMuted(id.rawValue) == false)
        #expect(try await summary(zebra.id).muteEnd == nil)
    }

    @Test("A person's mute is kept under their PersonID and covers their threads about a subject, never a group's")
    func personMuteCoversSubjectThreads() async throws {
        let direct = try await chats.conversation(with: Cast.zebra)
        let about = try await chats.conversation(with: Cast.zebra, about: "item:1")
        let other = try await chats.conversation(with: Cast.yak)
        try await chats.store.save(Conversation(group: "team"))

        let end = try await service.mute(Cast.person(Cast.zebra), for: .always)
        #expect(end == .distantFuture)
        #expect(mutes.isMuted(Cast.person(Cast.zebra)))
        #expect(try await summary(direct.id).personMuteEnd == .distantFuture)
        #expect(try await summary(about.id).personMuteEnd == .distantFuture)
        #expect(try await summary(about.id).muteEnd == nil)
        #expect(try await summary(other.id).personMuteEnd == nil)
        #expect(try await summary(.group("team")).personMuteEnd == nil)

        try await service.unmute(Cast.person(Cast.zebra))
        #expect(try await summary(about.id).personMuteEnd == nil)
    }

    @Test("A mute the service makes reports the list again")
    func muteReportsTheListAgain() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        var lists = await service.summaryUpdates().makeAsyncIterator()
        #expect(await lists.next()?.first?.muteEnd == nil)

        let end = try await service.mute(ConversationRecord.ID(zebra.id), for: .oneWeek)
        #expect(await lists.next()?.first?.muteEnd == end)
    }

    @Test("A mute made elsewhere, as on a person's profile, shows when the list is reported again")
    func muteElsewhereShowsWhenReportedAgain() async throws {
        _ = try await chats.conversation(with: Cast.zebra)
        var lists = await service.summaryUpdates().makeAsyncIterator()
        #expect(await lists.next()?.first?.personMuteEnd == nil)

        try mutes.mute(Cast.person(Cast.zebra), for: .always)
        service.reportAgain()
        #expect(await lists.next()?.first?.personMuteEnd == .distantFuture)
    }

    @Test("A length of no time unmutes, and the service says so")
    func noTimeUnmutes() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let id = ConversationRecord.ID(zebra.id)
        _ = try await service.mute(id, for: .always)

        #expect(try await service.mute(id, for: MuteLength(.zero)) == nil)
        #expect(mutes.isMuted(id.rawValue) == false)
    }
}
