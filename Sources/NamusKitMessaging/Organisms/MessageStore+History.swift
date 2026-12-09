import Foundation

extension MessageStore {
    /// A page of a conversation's history, oldest first: the latest messages, or those just before one already
    /// shown.
    ///
    /// ```swift
    /// var page = try await store.loadMessages(in: id, limit: 50)
    /// // Scrolled to the top:
    /// page = try await store.loadMessages(in: id, before: page.first?.id, limit: 50) + page
    /// ```
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The message the page ends just before, or nil, the default, for the latest messages.
    ///   - limit: The most messages to return.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    public func loadMessages(
        in conversationID: Conversation.ID,
        before message: Message.ID? = nil,
        limit: Int
    ) throws -> [Message] {
        guard limit > 0 else { return [] }
        guard let message else {
            return try database.query(
                """
                SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                ORDER BY sent_ms DESC, seq DESC LIMIT ?
                """,
                [.text(conversationID.description), .integer(Int64(limit))],
                Rows.message
            ).reversed()
        }
        let position = try position(of: message, in: conversationID)
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                AND (sent_ms < ? OR (sent_ms = ? AND seq < ?))
            ORDER BY sent_ms DESC, seq DESC LIMIT ?
            """,
            [
                .text(conversationID.description), .integer(position.sentMilliseconds),
                .integer(position.sentMilliseconds), .integer(position.sequence), .integer(Int64(limit))
            ],
            Rows.message
        ).reversed()
    }

    /// A page of a conversation's history, oldest first: the messages just after one already shown.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The message the page starts just after.
    ///   - limit: The most messages to return.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    public func loadMessages(
        in conversationID: Conversation.ID,
        after message: Message.ID,
        limit: Int
    ) throws -> [Message] {
        guard limit > 0 else { return [] }
        let position = try position(of: message, in: conversationID)
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                AND (sent_ms > ? OR (sent_ms = ? AND seq > ?))
            ORDER BY sent_ms, seq LIMIT ?
            """,
            [
                .text(conversationID.description), .integer(position.sentMilliseconds),
                .integer(position.sentMilliseconds), .integer(position.sequence), .integer(Int64(limit))
            ],
            Rows.message
        )
    }

    /// A page of a conversation's history, oldest first, from the first message sent at or after `date`: to jump to
    /// a day, or, from the distant past, to read a whole conversation page by page.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - date: The earliest sent date to return.
    ///   - limit: The most messages to return.
    public func loadMessages(in conversationID: Conversation.ID, sentSince date: Date, limit: Int) throws -> [Message] {
        guard limit > 0 else { return [] }
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ? AND sent_ms >= ?
            ORDER BY sent_ms, seq LIMIT ?
            """,
            [.text(conversationID.description), .integer(date.millisecondsSince1970), .integer(Int64(limit))],
            Rows.message
        )
    }
}
