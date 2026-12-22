import Foundation
import NamusKitIdentity
import NamusKitSync

extension MessageStore {
    // MARK: For the messenger

    /// The message with `id`, in `conversationID` and by `author` when they're given, or nil when the store holds
    /// none. Of several, this device's own comes first, then the one stored first.
    func loadMessage(
        _ id: Message.ID,
        in conversationID: Conversation.ID?,
        by author: Fingerprint?
    ) throws -> Message? {
        try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages
            WHERE id = ?1 AND (?2 IS NULL OR conversation_id = ?2) AND (?3 IS NULL OR author = ?3)
            ORDER BY is_outgoing DESC, seq LIMIT 1
            """,
            [
                .text(id.rawValue),
                conversationID.map { .text($0.description) } ?? .null,
                author.map { .blob($0.rawRepresentation) } ?? .null
            ],
            Rows.message
        ).first
    }

    /// The conversation in `scope` that holds a message with `id`, or nil when none does: a person's own
    /// conversation first, then this device's own message, then the one stored first.
    func conversationID(holding id: Message.ID, in scope: MessageScope) throws -> Conversation.ID? {
        let condition = scope.condition(on: "conversation_id")
        return try database.query(
            """
            SELECT conversation_id FROM messages WHERE id = ? AND \(condition.sql)
            ORDER BY conversation_id <> ?, is_outgoing DESC, seq LIMIT 1
            """,
            [.text(id.rawValue)] + condition.values + [.text(scope.firstConversationID.description)]
        ) { $0.text(0).flatMap(Conversation.ID.init) }.first ?? nil
    }

    /// Changes the message with `id`, in `conversationID` and by `author` when they're given, with `change`, which
    /// says whether it changed anything, and saves it if so.
    ///
    /// - Returns: The message as saved, or nil when the store holds no such message or nothing changed.
    @discardableResult
    func update(
        _ id: Message.ID,
        in conversationID: Conversation.ID? = nil,
        by author: Fingerprint? = nil,
        _ change: @Sendable (inout Message) throws -> Bool
    ) throws -> Message? {
        guard var message = try loadMessage(id, in: conversationID, by: author), try change(&message) else {
            return nil
        }
        try write(message)
        publish([.messagesSaved([message], in: message.conversationID)])
        return message
    }

    /// Changes the message with `key` with `change`, which says whether it changed anything, and saves it if so.
    ///
    /// - Returns: The message as saved, or nil when the store holds no such message or nothing changed.
    @discardableResult
    func update(_ key: Message.Key, _ change: @Sendable (inout Message) throws -> Bool) throws -> Message? {
        try update(key.id, in: key.conversationID, by: key.author, change)
    }

    /// Merges `state` into `participant`'s delivery state of the messages `author` sent with these IDs, in one
    /// transaction, as for one receipt.
    ///
    /// - Returns: The messages whose state changed, as saved.
    func mergeDeliveryState(
        _ state: DeliveryState,
        for participant: Fingerprint,
        of ids: [Message.ID],
        by author: Fingerprint
    ) throws -> [Message] {
        let changed = try database.transaction {
            var changed: [Message] = []
            for id in ids {
                guard var message = try loadMessage(id, in: nil, by: author),
                      message.mergeDeliveryState(state, for: participant)
                else { continue }
                try write(message)
                changed.append(message)
            }
            return changed
        }
        var order: [Conversation.ID] = []
        var byConversation: [Conversation.ID: [Message]] = [:]
        for message in changed {
            if byConversation[message.conversationID] == nil {
                order.append(message.conversationID)
            }
            byConversation[message.conversationID, default: []].append(message)
        }
        publish(order.map { .messagesSaved(byConversation[$0] ?? [], in: $0) })
        return changed
    }

    /// The conversation the store holds with `conversation`'s ID, or `conversation` itself, added now.
    ///
    /// - Returns: The conversation, and whether it was added now.
    func loadOrAdd(_ conversation: Conversation) throws -> (conversation: Conversation, isNew: Bool) {
        if let existing = try loadConversation(conversation.id) {
            return (existing, false)
        }
        try save(conversation)
        return (conversation, true)
    }

    /// The outgoing messages that haven't reached every participant, in history order: in one conversation or all,
    /// and sent from here before a date or at any time.
    func loadUndeliveredMessages(
        in conversationID: Conversation.ID? = nil,
        receivedBefore date: Date? = nil
    ) throws -> [Message] {
        try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages
            WHERE is_outgoing = 1 AND overall_state < ?1 AND (?2 IS NULL OR conversation_id = ?2)
                AND (?3 IS NULL OR received_ms < ?3)
            ORDER BY history_ms, seq
            """,
            [
                .integer(Int64(DeliveryState.delivered.storageCode)),
                conversationID.map { .text($0.description) } ?? .null,
                date.map { .integer($0.millisecondsSince1970) } ?? .null
            ],
            Rows.message
        )
    }

    /// The IDs of a conversation's incoming messages, and of those among them read and not deleted, oldest first.
    struct IncomingIDs {
        /// Every incoming message's ID.
        var all: [Message.ID] = []
        /// The IDs of the incoming messages that are read and not deleted.
        var read: [Message.ID] = []
    }

    /// The IDs of the incoming messages in a conversation, and of those read and not deleted, oldest first.
    func loadIncomingMessageIDs(in conversationID: Conversation.ID) throws -> IncomingIDs {
        let rows = try database.query(
            """
            SELECT id, is_read AND NOT is_deleted FROM messages WHERE conversation_id = ? AND is_outgoing = 0
            ORDER BY history_ms, seq
            """,
            [.text(conversationID.description)]
        ) { (id: Message.ID(rawValue: $0.text(0) ?? ""), isRead: $0.integer(1) != 0) }
        var incoming = IncomingIDs()
        for row in rows {
            guard let id = row.id else { continue }
            incoming.all.append(id)
            if row.isRead {
                incoming.read.append(id)
            }
        }
        return incoming
    }
}
