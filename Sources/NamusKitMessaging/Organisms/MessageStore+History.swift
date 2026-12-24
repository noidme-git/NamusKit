import Foundation

extension MessageStore {
    /// A page of a conversation's history, oldest first: the latest messages, or those just before one already
    /// shown.
    ///
    /// ```swift
    /// var page = try await store.loadMessages(in: id, limit: 50)
    /// // Scrolled to the top:
    /// page = try await store.loadMessages(in: id, before: page.first?.key, limit: 50) + page
    /// ```
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The key of the message the page ends just before, or nil, the default, for the latest messages.
    ///   - limit: The most messages to return.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    public func loadMessages(
        in conversationID: Conversation.ID,
        before message: Message.Key? = nil,
        limit: Int
    ) throws -> [Message] {
        let page = try log.recordingFailure(to: "load a page of", conversationID) {
            try queryMessages(in: conversationID, before: message, limit: limit)
        }
        log.debug("""
            Loaded \(page.count) messages of \(redacted: conversationID), \(limit) at most, before one: \
            \(message != nil)
            """)
        return page
    }

    private func queryMessages(
        in conversationID: Conversation.ID,
        before message: Message.Key?,
        limit: Int
    ) throws -> [Message] {
        guard limit > 0 else { return [] }
        guard let message else {
            return try database.query(
                """
                SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                ORDER BY history_ms DESC, seq DESC LIMIT ?
                """,
                [.text(conversationID.description), .integer(Int64(limit))],
                Rows.message
            ).reversed()
        }
        let position = try position(of: message, in: conversationID)
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                AND (history_ms < ? OR (history_ms = ? AND seq < ?))
            ORDER BY history_ms DESC, seq DESC LIMIT ?
            """,
            [
                .text(conversationID.description), .integer(position.historyMilliseconds),
                .integer(position.historyMilliseconds), .integer(position.sequence), .integer(Int64(limit))
            ],
            Rows.message
        ).reversed()
    }

    /// A page of a conversation's history, oldest first: the messages just after one already shown.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The key of the message the page starts just after.
    ///   - limit: The most messages to return.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    public func loadMessages(
        in conversationID: Conversation.ID,
        after message: Message.Key,
        limit: Int
    ) throws -> [Message] {
        let page = try log.recordingFailure(to: "load a page of", conversationID) {
            try queryMessages(in: conversationID, after: message, limit: limit)
        }
        log.debug("Loaded \(page.count) messages of \(redacted: conversationID) after one, \(limit) at most")
        return page
    }

    private func queryMessages(
        in conversationID: Conversation.ID,
        after message: Message.Key,
        limit: Int
    ) throws -> [Message] {
        guard limit > 0 else { return [] }
        let position = try position(of: message, in: conversationID)
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                AND (history_ms > ? OR (history_ms = ? AND seq > ?))
            ORDER BY history_ms, seq LIMIT ?
            """,
            [
                .text(conversationID.description), .integer(position.historyMilliseconds),
                .integer(position.historyMilliseconds), .integer(position.sequence), .integer(Int64(limit))
            ],
            Rows.message
        )
    }

    /// A page of a conversation's history, oldest first, from the first message filed at or after `date`: to jump to
    /// a day, or, from the distant past, to read a whole conversation page by page.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - date: The earliest ``Message/historyDate`` to return.
    ///   - limit: The most messages to return.
    public func loadMessages(in conversationID: Conversation.ID, since date: Date, limit: Int) throws -> [Message] {
        guard limit > 0 else {
            log.debug("Asked for a page of no messages of \(redacted: conversationID)")
            return []
        }
        let page = try log.recordingFailure(to: "load a page of", conversationID) {
            try database.query(
                """
                SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ? AND history_ms >= ?
                ORDER BY history_ms, seq LIMIT ?
                """,
                [.text(conversationID.description), .integer(date.millisecondsSince1970), .integer(Int64(limit))],
                Rows.message
            )
        }
        log.debug("Loaded \(page.count) messages of \(redacted: conversationID) from a date, \(limit) at most")
        return page
    }
}
