import Foundation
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
        /// When the conversation's own mute ends: `Date.distantFuture` for one until it's unmuted; nil while it has
        /// none. A row shows it muted until then, and a mute that has ended as none.
        public var muteEnd: Date?
        /// When the mute on its person ends, for a conversation with one person, as that mute covers every
        /// conversation with them: `Date.distantFuture` for one until they're unmuted; nil while they have none, and
        /// for a group's.
        public var personMuteEnd: Date?

        /// Creates a conversation's summary.
        ///
        /// - Parameters:
        ///   - conversation: The conversation.
        ///   - lastMessage: Its last message; none by default.
        ///   - unreadCount: How many messages in it are unread; none by default.
        ///   - muteEnd: When its own mute ends; not muted by default.
        ///   - personMuteEnd: When its person's mute ends; not muted by default.
        public init(
            conversation: ConversationRecord,
            lastMessage: MessageRecord? = nil,
            unreadCount: Int = 0,
            muteEnd: Date? = nil,
            personMuteEnd: Date? = nil
        ) {
            self.conversation = conversation
            self.lastMessage = lastMessage
            self.unreadCount = unreadCount
            self.muteEnd = muteEnd
            self.personMuteEnd = personMuteEnd
        }

        /// The conversation's identifier.
        public var id: ConversationRecord.ID {
            conversation.id
        }

        /// When the mute on it ends at `date`: the later of its own mute's end and its person's, of those still on;
        /// nil while neither is.
        func muteEnd(at date: Date) -> Date? {
            [muteEnd, personMuteEnd].compactMap { $0 }.filter { $0 > date }.max()
        }
    }
}
