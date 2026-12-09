import Foundation
import NamusKitCore
import NamusKitSync

extension MessageStore {
    // MARK: Retention

    /// Removes every message sent before `date`, in one conversation or in all of them, as for a setting that keeps
    /// messages for some days.
    ///
    /// The cutoff stays: a message sent before it that arrives later, as a copy a server serves again, isn't added.
    /// The outbox is left alone, so messages sent from here that haven't reached everyone still go;
    /// ``Messenger/removeMessages(sentBefore:in:)`` takes those out too.
    ///
    /// ```swift
    /// let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
    /// try await store.removeMessages(sentBefore: cutoff)
    /// ```
    ///
    /// - Parameters:
    ///   - date: Messages sent before it are removed.
    ///   - conversationID: The conversation, or nil, the default, for every conversation.
    /// - Returns: How many messages were removed.
    @discardableResult
    public func removeMessages(sentBefore date: Date, in conversationID: Conversation.ID? = nil) throws -> Int {
        let removed = try log.recordingFailure(to: "remove messages by retention") {
            try removeRows(sentBefore: date, in: conversationID)
        }
        var byConversation: [Conversation.ID: [Message.ID]] = [:]
        var order: [Conversation.ID] = []
        for (id, conversation) in removed {
            guard let messageID = Message.ID(rawValue: id), let conversationID = Conversation.ID(conversation) else {
                continue
            }
            if byConversation[conversationID] == nil {
                order.append(conversationID)
            }
            byConversation[conversationID, default: []].append(messageID)
        }
        publish(order.map { .messagesRemoved(byConversation[$0] ?? [], from: $0) })
        if let conversationID {
            log.info("Removed \(removed.count) messages of \(redacted: conversationID) by retention")
        } else {
            log.info("Removed \(removed.count) messages of \(order.count) conversations by retention")
        }
        return removed.count
    }

    /// Deletes the messages sent before `date` and keeps the cutoff, in one transaction.
    ///
    /// - Returns: Each removed message's ID and conversation, as stored, in history order.
    private func removeRows(sentBefore date: Date, in conversationID: Conversation.ID?) throws -> [(String, String)] {
        let cutoff = date.millisecondsSince1970
        let filter = conversationID.map { Database.Value.text($0.description) } ?? .null
        return try database.transaction {
            let rows = try database.query(
                """
                SELECT id, conversation_id FROM messages WHERE sent_ms < ? AND (?2 IS NULL OR conversation_id = ?2)
                ORDER BY sent_ms, seq
                """,
                [.integer(cutoff), filter]
            ) { cursor in (cursor.text(0) ?? "", cursor.text(1) ?? "") }
            try database.run(
                "DELETE FROM messages WHERE sent_ms < ? AND (?2 IS NULL OR conversation_id = ?2)",
                [.integer(cutoff), filter]
            )
            try database.run(
                """
                INSERT INTO retention (scope, kept_since_ms) VALUES (?, ?)
                ON CONFLICT(scope) DO UPDATE SET kept_since_ms = max(kept_since_ms, excluded.kept_since_ms)
                """,
                [.text(conversationID?.description ?? ""), .integer(cutoff)]
            )
            return rows
        }
    }

    /// Removes every conversation and message, and what the store remembers of removals and retention, as for a data
    /// wipe.
    public func removeAll() throws {
        try log.recordingFailure(to: "remove every message") {
            try database.transaction {
                try database.run("DELETE FROM messages")
                try database.run("DELETE FROM conversations")
                try database.run("DELETE FROM removed_messages")
                try database.run("DELETE FROM retention")
            }
            // Gives the freed pages back, so nothing deleted lingers in the file, then empties the write-ahead log,
            // which may still hold the pages until a checkpoint.
            try database.execute("VACUUM")
            try database.execute("PRAGMA wal_checkpoint(TRUNCATE)")
        }
        publish([.allRemoved])
        log.info("Removed every conversation and message")
    }

    /// Adds the store's step to a data wipe, in its ``DataWipe/Phase/erase`` phase.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step(wipeID) { try await self.removeAll() })
        log.debug("Added the step that removes every message to the registry")
    }
}
