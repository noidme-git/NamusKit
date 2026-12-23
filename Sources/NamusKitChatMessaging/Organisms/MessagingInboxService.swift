import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitMessaging
import NamusKitNotifications
import Synchronization

/// An inbox's service over NamusKitMessaging: the list and its changes from a `MessageStore`, actions through the
/// `Messenger` that keeps it, and mutes in the app's `MuteList`, the one its notifications follow.
///
/// - **Mutes.** A conversation's mute is kept under its record's identifier's text, and a person's under their
///   `PersonID`, which a conversation's person is named by whatever it's about, so a person's mute covers their
///   threads about a subject too, and never a group's. Every list reads the mutes as they are then.
/// - **Reporting again.** A `MuteList` tells no one when it changes, so the list is reported again after each mute
///   this service makes, and on ``reportAgain()``, for one made elsewhere, such as on a person's profile.
///
/// Marking read sends read receipts as the messenger's receipt policy allows, and removing a conversation also takes
/// its undelivered messages out of the outbox. Each call goes straight to theirs, which write what they do to their
/// own logs.
final class MessagingInboxService: InboxService {
    /// Where the conversations and their messages are kept.
    let store: MessageStore
    /// The messenger that marks read and removes, with what that sends or takes out of the outbox.
    let messenger: Messenger
    /// Where the mutes are kept.
    let mutes: MuteList
    /// The kind of part the messenger sends offers as.
    let offerKind: Message.Part.Kind
    /// The streams of the list open now, each by its own identifier, told when the mutes changed.
    private let mutesChanged = Mutex<[UUID: @Sendable () -> Void]>([:])

    init(store: MessageStore, messenger: Messenger, mutes: MuteList, offerKind: Message.Part.Kind) {
        self.store = store
        self.messenger = messenger
        self.mutes = mutes
        self.offerKind = offerKind
    }

    // MARK: The list

    func loadSummaries() async throws -> [ConversationRecord.Summary] {
        try await store.loadSummaries(includingArchived: true).map(summary)
    }

    func summaryUpdates() async -> AsyncStream<[ConversationRecord.Summary]> {
        /// What the list is made again for: the store's new list, or the mutes as they are now.
        enum Cause: Sendable {
            case listed([ConversationSummary])
            case mutesChanged
        }
        let lists = await store.summaryUpdates(includingArchived: true)
        let (causes, cause) = AsyncStream.makeStream(of: Cause.self)
        let (stream, continuation) = AsyncStream.makeStream(
            of: [ConversationRecord.Summary].self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let listener = UUID()
        mutesChanged.withLock { $0[listener] = { cause.yield(.mutesChanged) } }
        let task = Task { [self] in
            await withDiscardingTaskGroup { group in
                group.addTask {
                    for await list in lists {
                        cause.yield(.listed(list))
                    }
                    cause.finish()
                }
                group.addTask { [self] in
                    var latest: [ConversationSummary]?
                    for await next in causes {
                        if case .listed(let list) = next {
                            latest = list
                        }
                        if let latest {
                            continuation.yield(latest.map(summary))
                        }
                    }
                    continuation.finish()
                }
            }
        }
        continuation.onTermination = { [weak self] _ in
            task.cancel()
            self?.mutesChanged.withLock { $0[listener] = nil }
        }
        return stream
    }

    /// Reports the list again on every stream open, with the mutes as they are now: for a mute made elsewhere.
    func reportAgain() {
        for tell in mutesChanged.withLock({ Array($0.values) }) {
            tell()
        }
    }

    /// A summary as the inbox lists it, with the mutes on it and on its person as they are now.
    private func summary(_ summary: ConversationSummary) -> ConversationRecord.Summary {
        let conversation = ConversationRecord(summary.conversation)
        let person = summary.conversation.kind == .direct ? conversation.person : nil
        return ConversationRecord.Summary(
            conversation: conversation,
            lastMessage: summary.lastMessage.map { MessageRecord($0, offerKind: offerKind) },
            unreadCount: summary.unreadCount,
            muteEnd: mutes.muteEnd(for: conversation.id.rawValue),
            personMuteEnd: person.flatMap(mutes.muteEnd(for:))
        )
    }

    // MARK: Actions

    func setArchived(_ isArchived: Bool, for id: ConversationRecord.ID) async throws {
        try await store.updateConversation(MessengerConversationService.conversation(id)) { $0.isArchived = isArchived }
    }

    func mute(_ id: ConversationRecord.ID, for length: MuteLength) async throws -> Date? {
        try mutes.mute(id.rawValue, for: length)
        reportAgain()
        return mutes.muteEnd(for: id.rawValue)
    }

    func unmute(_ id: ConversationRecord.ID) async throws {
        try mutes.unmute(id.rawValue)
        reportAgain()
    }

    func mute(_ person: PersonID, for length: MuteLength) async throws -> Date? {
        try mutes.mute(person, for: length)
        reportAgain()
        return mutes.muteEnd(for: person)
    }

    func unmute(_ person: PersonID) async throws {
        try mutes.unmute(person)
        reportAgain()
    }

    func loadMessages(in id: ConversationRecord.ID, limit: Int) async throws -> [MessageRecord] {
        try await store.loadMessages(in: MessengerConversationService.conversation(id), limit: limit)
            .map { MessageRecord($0, offerKind: offerKind) }
    }

    func loadMessages(_ ids: [MessageRecord.ID], in id: ConversationRecord.ID) async throws -> [MessageRecord] {
        let messageIDs = ids.compactMap { Message.ID(rawValue: $0.rawValue) }
        return try await store.loadMessages(messageIDs, in: MessengerConversationService.conversation(id))
            .map { MessageRecord($0, offerKind: offerKind) }
    }

    func markRead(through key: MessageRecord.Key) async throws -> [MessageRecord] {
        try await messenger.markRead(through: MessengerConversationService.message(key))
            .map { MessageRecord($0, offerKind: offerKind) }
    }

    func removeConversation(_ id: ConversationRecord.ID) async throws {
        try await messenger.removeConversation(MessengerConversationService.conversation(id))
    }
}
