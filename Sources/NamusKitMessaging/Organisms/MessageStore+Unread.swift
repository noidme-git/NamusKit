import Foundation
import NamusKitCore
import NamusKitSync

extension MessageStore {
    // MARK: Unread

    /// How many incoming messages haven't been read, not counting deleted ones: in one conversation, or in all of
    /// them.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation, or nil, the default, for every conversation.
    ///   - includingMuted: Whether to count muted conversations when counting all of them, as an app badge may not;
    ///     true by default.
    public func unreadCount(in conversationID: Conversation.ID? = nil, includingMuted: Bool = true) throws -> Int {
        let count: Int64? = try log.recordingFailure(to: "count unread messages") {
            if let conversationID {
                try database.integer(
                    """
                    SELECT count(*) FROM messages
                    WHERE conversation_id = ? AND is_outgoing = 0 AND is_read = 0 AND is_deleted = 0
                    """,
                    [.text(conversationID.description)]
                )
            } else {
                try database.integer(
                    """
                    SELECT count(*) FROM messages m JOIN conversations c ON c.id = m.conversation_id
                    WHERE m.is_outgoing = 0 AND m.is_read = 0 AND m.is_deleted = 0 AND (? OR c.is_muted = 0)
                    """,
                    [.integer(includingMuted ? 1 : 0)]
                )
            }
        }
        if let conversationID {
            log.debug("\(count ?? 0) unread in \(redacted: conversationID)")
        } else {
            log.debug("\(count ?? 0) unread in every conversation, muted ones too \(includingMuted)")
        }
        return Int(count ?? 0)
    }

    /// Marks every incoming message in a conversation as read, up to and including `message` in history order.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The last message read, such as the latest one on screen.
    /// - Returns: The messages this marked read, oldest first: those that weren't already, for read receipts.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    @discardableResult
    public func markRead(in conversationID: Conversation.ID, through message: Message.ID) throws -> [Message] {
        let marked = try log.recordingFailure(to: "mark as read the messages of", conversationID) {
            try markRows(in: conversationID, through: message)
        }
        log.debug("Marked \(marked.count) messages of \(redacted: conversationID) read, through \(redacted: message)")
        if !marked.isEmpty {
            publish([.messagesSaved(marked, in: conversationID)])
        }
        return marked
    }

    /// Marks the incoming messages read through `message`, in one transaction.
    ///
    /// - Returns: The messages this marked read, oldest first.
    private func markRows(in conversationID: Conversation.ID, through message: Message.ID) throws -> [Message] {
        let position = try position(of: message, in: conversationID)
        let unreadCondition = """
            conversation_id = ? AND is_outgoing = 0 AND is_read = 0
                AND (sent_ms < ? OR (sent_ms = ? AND seq <= ?))
            """
        let values: [Database.Value] = [
            .text(conversationID.description), .integer(position.sentMilliseconds),
            .integer(position.sentMilliseconds), .integer(position.sequence)
        ]
        return try database.transaction {
            let unread = try database.query(
                "SELECT \(Rows.messageColumns) FROM messages WHERE \(unreadCondition) ORDER BY sent_ms, seq",
                values,
                Rows.message
            )
            try database.run("UPDATE messages SET is_read = 1 WHERE \(unreadCondition)", values)
            return unread.map { message in
                var read = message
                read.isRead = true
                return read
            }
        }
    }
}
