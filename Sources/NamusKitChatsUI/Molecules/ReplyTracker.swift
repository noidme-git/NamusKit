import NamusKitChatUI

/// Which conversations have an unread message that replies to one of the person's own: the mark a row shows to say
/// a message there is meant for them.
///
/// Finding out reads the conversation's latest messages, so the tracker remembers what it found for each conversation
/// and asks for a conversation again only once its latest message or its unread count changes.
struct ReplyTracker: Sendable {
    /// What a conversation's answer was found for.
    struct Mark: Sendable, Equatable {
        var lastMessage: MessageRecord.Key?
        var unreadCount: Int

        init(_ summary: ConversationRecord.Summary) {
            lastMessage = summary.lastMessage?.key
            unreadCount = summary.unreadCount
        }
    }

    /// An answer, and what it was found for.
    private struct Answer: Sendable {
        var mark: Mark
        var repliesToYou: Bool
    }

    /// The most messages read to find the unread ones of a conversation.
    static let maximumWindow = 200

    private var answers: [ConversationRecord.ID: Answer] = [:]

    /// The conversations with an unread reply to the person, as last found.
    var conversationsWithReplies: Set<ConversationRecord.ID> {
        Set(answers.filter(\.value.repliesToYou).keys)
    }

    /// The conversations of `summaries` to look at again: those with something unread whose latest message or unread
    /// count changed since they were last looked at. Forgets the answers for every other conversation that has nothing
    /// unread, or is gone.
    mutating func conversationsToCheck(in summaries: [ConversationRecord.Summary]) -> [ConversationRecord.Summary] {
        let unread = summaries.filter { $0.unreadCount > 0 }
        let unreadIDs = Set(unread.map(\.id))
        answers = answers.filter { unreadIDs.contains($0.key) }
        return unread.filter { answers[$0.id]?.mark != Mark($0) }
    }

    /// Keeps what was found for a conversation.
    mutating func record(_ repliesToYou: Bool, for summary: ConversationRecord.Summary) {
        answers[summary.id] = Answer(mark: Mark(summary), repliesToYou: repliesToYou)
    }

    /// Forgets what was found for a conversation, as once it's removed.
    mutating func forget(_ id: ConversationRecord.ID) {
        answers[id] = nil
    }

    /// How many of a conversation's latest messages to read to find its unread ones: those, and a few of the person's
    /// own that may have come after them, up to ``maximumWindow``.
    static func window(for unreadCount: Int) -> Int {
        min(max(unreadCount, 0) + 20, maximumWindow)
    }

    /// The messages among `messages` that the person hasn't read: from someone else, and not deleted.
    static func unread(in messages: [MessageRecord]) -> [MessageRecord] {
        messages.filter { $0.direction == .incoming && !$0.isRead && !$0.isDeleted }
    }

    /// Whether one of `unread` replies to one of the person's own messages in `conversation`, among `quoted`: the
    /// messages the unread ones reply to.
    static func repliesToYou(
        unread: [MessageRecord],
        quoted: [MessageRecord],
        in conversation: ConversationRecord.ID
    ) -> Bool {
        let own = Set(
            quoted.filter { $0.direction == .outgoing && $0.key.conversationID == conversation }.map(\.key.id)
        )
        return unread.contains { $0.inReplyTo.map(own.contains) ?? false }
    }
}
