import Foundation
import NamusKitCore
import NamusKitSync

extension MessageStore {
    // MARK: Retention

    /// Removes every message this device took in before `date`, in one conversation or in all of them, as for a
    /// setting that keeps messages for some days, or to clear a conversation.
    ///
    /// It goes by each message's ``Message/receivedDate``, so a message that arrives late, as from someone who was
    /// offline, is kept as long as one that came on time. The store remembers each message it removes, so a copy that
    /// arrives again stays out, and the cutoff: a message that arrives before it, which happens only when `date` is
    /// later than now, isn't added, though one this device sends is. The outbox is left alone, so messages sent from
    /// here that haven't reached everyone still go; ``Messenger/removeMessages(before:in:)`` takes those out too.
    ///
    /// ```swift
    /// let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
    /// try await store.removeMessages(before: cutoff)
    /// ```
    ///
    /// - Parameters:
    ///   - date: Messages taken in before it are removed.
    ///   - conversationID: The conversation, or nil, the default, for every conversation.
    /// - Returns: How many messages were removed.
    @discardableResult
    public func removeMessages(before date: Date, in conversationID: Conversation.ID? = nil) throws -> Int {
        let (removed, count) = try log.recordingFailure(to: "remove messages by retention") {
            try removeRows(before: date, in: conversationID)
        }
        var byConversation: [Conversation.ID: [Message.Key]] = [:]
        var order: [Conversation.ID] = []
        for key in removed {
            if byConversation[key.conversationID] == nil {
                order.append(key.conversationID)
            }
            byConversation[key.conversationID, default: []].append(key)
        }
        publish(order.map { .messagesRemoved(byConversation[$0] ?? [], from: $0) })
        if let conversationID {
            log.info("Removed \(count) messages of \(redacted: conversationID) by retention")
        } else {
            log.info("Removed \(count) messages of \(order.count) conversations by retention")
        }
        return count
    }

    /// Deletes the messages taken in before `date`, remembering each, and keeps the cutoff, in one transaction.
    ///
    /// - Returns: The removed messages' keys, in history order, and how many were removed, those whose rows don't read
    ///   as one too.
    private func removeRows(
        before date: Date,
        in conversationID: Conversation.ID?
    ) throws -> (keys: [Message.Key], count: Int) {
        let cutoff = date.millisecondsSince1970
        var condition = "received_ms < ?"
        var values: [SQLiteValue] = [.integer(cutoff)]
        if let conversationID {
            condition += " AND conversation_id = ?"
            values.append(.text(conversationID.description))
        }
        return try database.transaction {
            let keys = try remember(removalsWhere: condition, values)
            try database.run("DELETE FROM messages WHERE \(condition)", values)
            let count = database.changeCount
            try database.run(
                """
                INSERT INTO retention (scope, kept_since_ms) VALUES (?, ?)
                ON CONFLICT(scope) DO UPDATE SET kept_since_ms = max(kept_since_ms, excluded.kept_since_ms)
                """,
                [.text(conversationID?.description ?? ""), .integer(cutoff)]
            )
            return (keys, count)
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
