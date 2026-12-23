import Foundation
import NamusKitCore
import NamusKitSync

extension MessageStore {
    // MARK: Unread

    /// How many incoming messages haven't been read, not counting deleted ones: in one conversation, or in all of
    /// them. Muted conversations count too: an app that leaves them out of a badge asks its mute list which they are.
    ///
    /// - Parameter conversationID: The conversation, or nil, the default, for every conversation.
    public func unreadCount(in conversationID: Conversation.ID? = nil) throws -> Int {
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
                    "SELECT count(*) FROM messages WHERE is_outgoing = 0 AND is_read = 0 AND is_deleted = 0"
                )
            }
        }
        if let conversationID {
            log.debug("\(count ?? 0) unread in \(redacted: conversationID)")
        } else {
            log.debug("\(count ?? 0) unread in every conversation")
        }
        return Int(count ?? 0)
    }

    /// Marks every incoming message in a conversation as read, up to and including one in history order.
    ///
    /// - Parameter message: The key of the last message read, such as the latest one on screen, in the conversation
    ///   to mark.
    /// - Returns: The messages this marked read, oldest first: those that weren't already, for read receipts.
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message.
    @discardableResult
    public func markRead(through message: Message.Key) throws -> [Message] {
        let conversationID = message.conversationID
        let marked = try log.recordingFailure(to: "mark as read the messages of", conversationID) {
            try markRows(through: message)
        }
        log.debug("""
            Marked \(marked.count) messages of \(redacted: conversationID) read, through \(redacted: message.id)
            """)
        if !marked.isEmpty {
            publish([.messagesSaved(marked, in: conversationID)])
        }
        return marked
    }

    /// Marks the incoming messages read through `message`, in one transaction.
    ///
    /// - Returns: The messages this marked read, oldest first.
    private func markRows(through message: Message.Key) throws -> [Message] {
        let conversationID = message.conversationID
        let position = try position(of: message, in: conversationID)
        let unreadCondition = """
            conversation_id = ? AND is_outgoing = 0 AND is_read = 0
                AND (history_ms < ? OR (history_ms = ? AND seq <= ?))
            """
        let values: [SQLiteValue] = [
            .text(conversationID.description), .integer(position.historyMilliseconds),
            .integer(position.historyMilliseconds), .integer(position.sequence)
        ]
        return try database.transaction {
            let unread = try database.query(
                "SELECT \(Rows.messageColumns) FROM messages WHERE \(unreadCondition) ORDER BY history_ms, seq",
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
