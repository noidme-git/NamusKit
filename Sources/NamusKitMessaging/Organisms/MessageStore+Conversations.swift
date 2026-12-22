import Foundation
import NamusKitCore
import NamusKitIdentity

extension MessageStore {
    // MARK: Conversations

    /// Adds a conversation, or saves changes to one the store holds, such as its title or flags.
    ///
    /// It replaces all the conversation holds. To change one flag or the title of a conversation that may change
    /// elsewhere meanwhile, use ``updateConversation(_:_:)``, so as not to undo another change.
    ///
    /// - Throws: ``MessagingError/invalidConversation`` for a conversation that isn't well formed: a group's needs a
    ///   valid identifier, and can't be a request.
    public func save(_ conversation: Conversation) throws {
        try log.recordingFailure(to: "save conversation", conversation.id) {
            guard conversation.isValid else { throw MessagingError.invalidConversation }
            try write(conversation)
        }
        log.debug("""
            Saved conversation \(redacted: conversation.id): muted \(conversation.isMuted), archived \
            \(conversation.isArchived), a request \(conversation.isRequest)
            """)
        publish([.conversationSaved(conversation)])
    }

    /// The conversation with `id`, or nil when the store holds none.
    public func loadConversation(_ id: Conversation.ID) throws -> Conversation? {
        let conversation = try log.recordingFailure(to: "load conversation", id) {
            try readConversation(id)
        }
        log.debug("Loaded conversation \(redacted: id): found \(conversation != nil)")
        return conversation
    }

    /// The conversations with the person whose fingerprint is `person`: the one with them first, then the threads
    /// with them about a subject, in the order of their subjects' bytes.
    ///
    /// The threads' IDs share a prefix, so they're read as a range of the conversations' primary key.
    public func loadConversations(with person: Fingerprint) throws -> [Conversation] {
        let scope = MessageScope.person(person)
        let condition = scope.condition(on: "id")
        let conversations = try log.recordingFailure(to: "load the conversations with", person) {
            try database.query(
                "SELECT \(Rows.conversationColumns) FROM conversations WHERE \(condition.sql) ORDER BY id <> ?, id",
                condition.values + [.text(scope.firstConversationID.description)],
                Rows.conversation
            )
        }
        log.debug("Loaded \(conversations.count) conversations with \(redacted: person)")
        return conversations
    }

    /// Changes the conversation with `id` as the store holds it now, and saves it if `change` changed anything, in one
    /// step that nothing else the store does comes between: for a flag or a title that may change elsewhere meanwhile,
    /// which loading the conversation and saving it afterwards would undo.
    ///
    /// ```swift
    /// try await store.updateConversation(chat.id) { $0.isArchived = true }
    /// ```
    ///
    /// - Parameters:
    ///   - id: The conversation.
    ///   - change: Changes the conversation, and returns what the caller wants back, such as the conversation as
    ///     changed. It runs on the store's queue, in the middle of its work, so keep it quick.
    /// - Returns: What `change` returned.
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no such conversation, and
    ///   ``MessagingError/invalidConversation`` when the change leaves it ill formed, as ``save(_:)-(Conversation)``
    ///   says; then nothing is saved.
    @discardableResult
    public func updateConversation<Value: Sendable>(
        _ id: Conversation.ID,
        _ change: @Sendable (inout Conversation) -> Value
    ) throws -> Value {
        let (value, updated) = try log.recordingFailure(to: "update conversation", id) {
            () throws -> (Value, Conversation?) in
            guard let stored = try readConversation(id) else { throw MessagingError.conversationNotFound }
            var conversation = stored
            let value = change(&conversation)
            guard conversation != stored else { return (value, nil) }
            guard conversation.isValid else { throw MessagingError.invalidConversation }
            try write(conversation)
            return (value, conversation)
        }
        guard let updated else {
            log.debug("The change left conversation \(redacted: id) as it was: nothing saved")
            return value
        }
        log.debug("""
            Updated conversation \(redacted: id): muted \(updated.isMuted), archived \(updated.isArchived), a \
            request \(updated.isRequest)
            """)
        publish([.conversationSaved(updated)])
        return value
    }

    /// Every conversation as a list shows it, the most recently active first: by the history date of each one's
    /// latest message, and of two filed at the same moment, the one added later first; then those without messages,
    /// the most recently added first.
    ///
    /// - Parameter includingArchived: Whether to list archived conversations too; true by default.
    public func loadSummaries(includingArchived: Bool = true) throws -> [ConversationSummary] {
        let summaries = try log.recordingFailure(to: "list conversations") {
            try querySummaries(includingArchived: includingArchived)
        }
        log.debug("Listed \(summaries.count) conversations, archived ones too \(includingArchived)")
        return summaries
    }

    /// Every conversation as a list shows it, read in one query.
    private func querySummaries(includingArchived: Bool) throws -> [ConversationSummary] {
        // One query: each conversation's latest message comes from the history index, its unread count from the
        // index of unread messages.
        let conversationColumns = Rows.conversationColumns
            .split(separator: ",")
            .map { "c.\($0.trimmingCharacters(in: .whitespaces))" }
            .joined(separator: ", ")
        let messageColumns = Rows.messageColumns
            .split(separator: ",")
            .map { "m.\($0.trimmingCharacters(in: .whitespacesAndNewlines))" }
            .joined(separator: ", ")
        return try database.query(
            """
            SELECT \(conversationColumns),
                (SELECT count(*) FROM messages u WHERE u.conversation_id = c.id
                    AND u.is_outgoing = 0 AND u.is_read = 0 AND u.is_deleted = 0),
                \(messageColumns)
            FROM conversations c
            LEFT JOIN messages m ON m.seq = (
                SELECT l.seq FROM messages l WHERE l.conversation_id = c.id
                ORDER BY l.history_ms DESC, l.seq DESC LIMIT 1
            )
            WHERE ? OR c.is_archived = 0
            ORDER BY m.seq IS NULL, m.history_ms DESC, m.seq DESC, c.rowid DESC
            """,
            [.integer(includingArchived ? 1 : 0)]
        ) { cursor in
            let unreadColumn = Rows.conversationColumnCount
            let messageColumn = unreadColumn + 1
            return ConversationSummary(
                conversation: try Rows.conversation(cursor),
                lastMessage: cursor.isNull(messageColumn) ? nil : try Rows.message(cursor, from: messageColumn),
                unreadCount: Int(cursor.integer(unreadColumn))
            )
        }
    }

    /// Removes a conversation and every message in it. Does nothing when the store holds none with `id`.
    ///
    /// Its messages stay out: copies of them that arrive again aren't added back. The outbox is left alone, so
    /// messages sent from here that haven't reached everyone still go; ``Messenger/removeConversation(_:)`` takes
    /// those out too.
    public func removeConversation(_ id: Conversation.ID) throws {
        let removed = try log.recordingFailure(to: "remove conversation", id) {
            try database.transaction {
                let keys = try remember(removalsWhere: "conversation_id = ?", [.text(id.description)])
                try database.run("DELETE FROM messages WHERE conversation_id = ?", [.text(id.description)])
                try database.run("DELETE FROM conversations WHERE id = ?", [.text(id.description)])
                return (keys, database.changeCount > 0)
            }
        }
        if removed.1 {
            log.info("Removed conversation \(redacted: id) and its \(removed.0.count) messages")
        } else {
            log.debug("Held no conversation \(redacted: id): removed \(removed.0.count) messages")
        }
        var changes: [Change] = []
        if !removed.0.isEmpty {
            changes.append(.messagesRemoved(removed.0, from: id))
        }
        if removed.1 {
            changes.append(.conversationRemoved(id))
        }
        publish(changes)
    }

    // MARK: Internals

    /// The conversation with `id` as stored, or nil.
    private func readConversation(_ id: Conversation.ID) throws -> Conversation? {
        try database.query(
            "SELECT \(Rows.conversationColumns) FROM conversations WHERE id = ?",
            [.text(id.description)],
            Rows.conversation
        ).first
    }

    /// Adds `conversation`, or replaces all the store holds of the one with its ID.
    private func write(_ conversation: Conversation) throws {
        try database.run(
            """
            INSERT INTO conversations (\(Rows.conversationColumns)) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET participants = excluded.participants, title = excluded.title,
                is_muted = excluded.is_muted, is_archived = excluded.is_archived, is_request = excluded.is_request
            """,
            Rows.values(of: conversation)
        )
    }
}
