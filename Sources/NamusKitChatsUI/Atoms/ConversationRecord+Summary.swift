import NamusKitChatUI

extension ConversationRecord {
    /// A conversation as an inbox lists it: the conversation, its last message, and how much of it is unread.
    ///
    /// An ``InboxService`` gives these, the most recently active first.
    public struct Summary: Sendable, Hashable, Identifiable {
        /// The conversation.
        public var conversation: ConversationRecord
        /// Its last message, in history order; nil while it has none.
        public var lastMessage: MessageRecord?
        /// How many messages from others in it haven't been read, not counting deleted ones.
        public var unreadCount: Int
        /// Whether the person muted it, or muted its person, so its new messages don't alert them.
        public var isMuted: Bool

        /// Creates a conversation's summary.
        ///
        /// - Parameters:
        ///   - conversation: The conversation.
        ///   - lastMessage: Its last message; none by default.
        ///   - unreadCount: How many messages in it are unread; none by default.
        ///   - isMuted: Whether it's muted; false by default.
        public init(
            conversation: ConversationRecord,
            lastMessage: MessageRecord? = nil,
            unreadCount: Int = 0,
            isMuted: Bool = false
        ) {
            self.conversation = conversation
            self.lastMessage = lastMessage
            self.unreadCount = unreadCount
            self.isMuted = isMuted
        }

        /// The conversation's identifier.
        public var id: ConversationRecord.ID {
            conversation.id
        }
    }
}
