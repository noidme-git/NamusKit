import NamusKitIdentity

extension Message {
    /// What names one message on this device: its conversation, its author and its ID.
    ///
    /// The author picks a message's ID, so it's unique only among their own messages in one conversation: someone
    /// else can send a message with an ID they saw, in this conversation or another. So a store keeps a message by its
    /// key, and whatever acts on one message here, such as reacting to it, removing it or paging from it, takes its
    /// key, and reaches only that message.
    ///
    /// ```swift
    /// try await messenger.react(to: message.key, with: "👍")
    /// ```
    public struct Key: Sendable, Hashable, CustomStringConvertible {
        /// The conversation the message is in.
        public var conversationID: Conversation.ID
        /// Who wrote it.
        public var author: Fingerprint
        /// Its ID, as its author gave it.
        public var id: ID

        /// The key of the message `author` wrote with `id` in the conversation with `conversationID`.
        public init(conversationID: Conversation.ID, author: Fingerprint, id: ID) {
            self.conversationID = conversationID
            self.author = author
            self.id = id
        }

        /// The key as text, for a log to write redacted: the conversation, the author's fingerprint in hexadecimal,
        /// and the ID.
        public var description: String {
            "\(conversationID) \(author.hexEncodedString()) \(id)"
        }
    }

    /// The message's key: its conversation, author and ID.
    public var key: Key {
        Key(conversationID: conversationID, author: author, id: id)
    }
}
