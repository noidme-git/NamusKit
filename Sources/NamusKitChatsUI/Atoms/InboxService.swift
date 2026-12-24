import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitNotifications

/// What an ``InboxModel`` reads from and does to the conversations it lists, in the app's own identifiers.
///
/// Implement it over wherever the app keeps its conversations: a messaging kit on the device, a server of its own, or
/// a script for tests and previews. Conversations are named by NamusKitChatUI's `ConversationRecord.ID` and messages
/// by `MessageRecord.Key`, the same records the conversation screens read, so one adapter serves both.
///
/// The model shows what ``summaryUpdates()`` reports, so the stream must report the list again after every change,
/// those its own actions make included. A timed mute is the exception: the model shows it ended at its end, so the
/// service needn't report the list again then. What a call throws, the model writes to its log and turns into an
/// ``InboxError``.
///
/// ```swift
/// struct ServerInbox: InboxService {
///     let api: ChatAPI
///
///     func loadSummaries() async throws -> [ConversationRecord.Summary] {
///         try await api.conversations().map(\.summary)
///     }
///     // …
/// }
/// ```
public protocol InboxService: Sendable {
    /// Every conversation, archived ones and requests too, the most recently active first.
    func loadSummaries() async throws -> [ConversationRecord.Summary]

    /// A stream of the list ``loadSummaries()`` gives: now, and again after every change.
    func summaryUpdates() async -> AsyncStream<[ConversationRecord.Summary]>

    /// Archives a conversation, or takes it out of the archive, where every screen sees it.
    func setArchived(_ isArchived: Bool, for id: ConversationRecord.ID) async throws

    /// Mutes a conversation for `length`, replacing any mute it had, where notifications and every screen see it, such
    /// as in the app's `MuteList` under the conversation's ID. A length of no time, or less, unmutes it.
    ///
    /// - Returns: When the mute ends, as the next list gives it: `Date.distantFuture` for one until it's unmuted; nil
    ///   when the length unmuted it.
    func mute(_ id: ConversationRecord.ID, for length: MuteLength) async throws -> Date?

    /// Takes a conversation's own mute off. A mute on its person stays.
    func unmute(_ id: ConversationRecord.ID) async throws

    /// Mutes a person for `length`, replacing any mute they had: every conversation with them, those about a subject
    /// included, and never a group's. A length of no time, or less, unmutes them.
    ///
    /// - Returns: When the mute ends, as the next list gives it: `Date.distantFuture` for one until they're unmuted;
    ///   nil when the length unmuted them.
    func mute(_ person: PersonID, for length: MuteLength) async throws -> Date?

    /// Takes a person's mute off. A conversation's own mute stays.
    func unmute(_ person: PersonID) async throws

    /// A conversation's latest messages, at most `limit` of them, in history order.
    func loadMessages(in id: ConversationRecord.ID, limit: Int) async throws -> [MessageRecord]

    /// The messages of a conversation with these identifiers, whoever wrote them, in history order: for the messages
    /// replies quote, which name them by identifier alone.
    func loadMessages(_ ids: [MessageRecord.ID], in id: ConversationRecord.ID) async throws -> [MessageRecord]

    /// Marks the messages from others in the message's conversation read, up to and including it, and sends read
    /// receipts as the app's policy allows.
    ///
    /// - Returns: The messages this marked read.
    func markRead(through key: MessageRecord.Key) async throws -> [MessageRecord]

    /// Removes a conversation and its messages from this device, and anything of it still waiting to be sent.
    func removeConversation(_ id: ConversationRecord.ID) async throws
}
