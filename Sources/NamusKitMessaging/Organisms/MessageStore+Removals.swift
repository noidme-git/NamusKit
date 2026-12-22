import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync

extension MessageStore {
    // MARK: Removals

    /// Why the store keeps out a message it doesn't hold.
    enum Exclusion: Sendable, Hashable {
        /// The store removed the message, or drops it by retention, as its person asked.
        case removed
        /// It was sent before the store's memory of removals begins, so the store can't tell it from a copy of one it
        /// removed and forgot.
        case tooOld
    }

    /// What keeps out the message `author` sent with `id` in `conversationID`, or nil when nothing does.
    ///
    /// The store remembers a removal for ``removalMemory`` after it, and a message is removed after it was sent, so it
    /// can tell only for a message sent since then: one sent earlier may have been removed and forgotten, such as a
    /// stored copy of sealed data sent again, and stays out. A removal it remembers counts first, as it says what the
    /// message is: a copy of one removed here.
    ///
    /// - Parameters:
    ///   - author: Who wrote it, or nil when only its ID is known, as for the message a reaction names: then the
    ///     removal of any author's message with the ID counts.
    ///   - sentDate: When it was sent, or a date it can't have been sent after, as its author's change to it shows;
    ///     nil when not even that is known: then only a removal the store remembers counts.
    func exclusion(
        of id: Message.ID,
        in conversationID: Conversation.ID,
        by author: Fingerprint?,
        sentNoLaterThan sentDate: Date?
    ) throws -> Exclusion? {
        let removed = try database.integer(
            """
            SELECT 1 FROM removed_messages
            WHERE conversation_id = ?1 AND (?2 IS NULL OR author = ?2) AND id = ?3 LIMIT 1
            """,
            [
                .text(conversationID.description),
                author.map { .blob($0.rawRepresentation) } ?? .null,
                .text(id.rawValue)
            ]
        )
        guard removed == nil else { return .removed }
        guard let sentDate else { return nil }
        guard sentDate >= now().addingTimeInterval(-Self.removalMemory) else { return .tooOld }
        let keptSince = try database.integer(
            "SELECT max(kept_since_ms) FROM retention WHERE scope IN ('', ?)",
            [.text(conversationID.description)]
        )
        guard let keptSince, sentDate.millisecondsSince1970 < keptSince else { return nil }
        return .removed
    }

    /// Removes `message`, and remembers that it did.
    func removeMessage(_ message: Message) throws {
        let values: [SQLiteValue] = [
            .text(message.conversationID.description), .blob(message.author.rawRepresentation),
            .text(message.id.rawValue)
        ]
        try database.transaction {
            try database.run(
                "DELETE FROM messages WHERE conversation_id = ? AND author = ? AND id = ?",
                values
            )
            try rememberRemoval(values)
        }
        publish([.messagesRemoved([message.id], from: message.conversationID)])
    }

    /// Remembers the removal of the messages that `condition` selects, before they're deleted, and forgets removals
    /// too old to matter. Run it inside the transaction that deletes them.
    ///
    /// - Returns: The messages' IDs and conversations, in history order.
    func remember(
        removalsWhere condition: String,
        _ values: [SQLiteValue]
    ) throws -> [(id: Message.ID, conversationID: Conversation.ID)] {
        let removed = try database.query(
            "SELECT id, conversation_id FROM messages WHERE \(condition) ORDER BY sent_ms, seq",
            values
        ) { cursor in
            (cursor.text(0).flatMap(Message.ID.init(rawValue:)), cursor.text(1).flatMap(Conversation.ID.init))
        }
        try database.run(
            """
            INSERT OR REPLACE INTO removed_messages (conversation_id, author, id, removed_ms)
            SELECT conversation_id, author, id, ? FROM messages WHERE \(condition)
            """,
            [.integer(now().millisecondsSince1970)] + values
        )
        try forgetOldRemovals()
        return removed.compactMap { id, conversationID in
            guard let id, let conversationID else { return nil }
            return (id, conversationID)
        }
    }

    /// Remembers the removal of the message with these conversation, author and ID values.
    private func rememberRemoval(_ values: [SQLiteValue]) throws {
        try database.run(
            "INSERT OR REPLACE INTO removed_messages (conversation_id, author, id, removed_ms) VALUES (?, ?, ?, ?)",
            values + [.integer(now().millisecondsSince1970)]
        )
        try forgetOldRemovals()
    }

    private func forgetOldRemovals() throws {
        let cutoff = now().addingTimeInterval(-Self.removalMemory).millisecondsSince1970
        try database.run("DELETE FROM removed_messages WHERE removed_ms < ?", [.integer(cutoff)])
    }
}
