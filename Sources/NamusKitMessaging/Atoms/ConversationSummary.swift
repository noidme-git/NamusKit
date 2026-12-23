import Foundation

/// A conversation as a list of conversations shows it: the conversation, its latest message and how many messages
/// wait to be read.
public struct ConversationSummary: Sendable, Hashable, Identifiable {
    /// The conversation.
    public var conversation: Conversation

    /// The latest message in history order, or nil when there's none.
    public var lastMessage: Message?

    /// How many incoming messages haven't been read, not counting deleted ones.
    public var unreadCount: Int

    /// The conversation's ID.
    public var id: Conversation.ID {
        conversation.id
    }

    /// Creates a summary.
    public init(conversation: Conversation, lastMessage: Message?, unreadCount: Int) {
        self.conversation = conversation
        self.lastMessage = lastMessage
        self.unreadCount = unreadCount
    }
}
