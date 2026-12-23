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

    /// The conversation the store holds with `conversation`'s ID, or `conversation` itself, added now: as a request
    /// when it starts as one (see ``isRequest(_:heldAsRequest:)``), whatever `conversation` says.
    ///
    /// It reads and adds in one step that nothing else the store does comes between, so an accept that comes meanwhile
    /// is never missed.
    ///
    /// - Parameter isHeldAsRequest: Whether the sender policy holds the person as a request; false, the default, for
    ///   one this device starts.
    /// - Returns: The conversation, and whether it was added now.
    func loadOrAdd(
        _ conversation: Conversation,
        heldAsRequest isHeldAsRequest: Bool = false
    ) throws -> (conversation: Conversation, isNew: Bool) {
        if let existing = try loadConversation(conversation.id) {
            return (existing, false)
        }
        var conversation = conversation
        conversation.isRequest = try startsAsRequest(conversation.id, heldAsRequest: isHeldAsRequest)
        try save(conversation)
        return (conversation, true)
    }

    /// Whether the conversation with `id` is a request: as the store holds it; or, for one it doesn't hold, whether it
    /// would start as one, since a request is about a person: when the sender policy holds its person as a request,
    /// `isHeldAsRequest`, and no conversation with them is accepted. A group's never is.
    func isRequest(_ id: Conversation.ID, heldAsRequest isHeldAsRequest: Bool) throws -> Bool {
        if let stored = try database.integer(
            "SELECT is_request FROM conversations WHERE id = ?", [.text(id.description)]
        ) {
            return stored != 0
        }
        return try startsAsRequest(id, heldAsRequest: isHeldAsRequest)
    }

    /// Accepts every conversation with `person` that's a request, in one step that nothing else the store does comes
    /// between, so a conversation with them that starts meanwhile is accepted here, or starts accepted.
    ///
    /// - Returns: The IDs of the incoming messages in each conversation it accepted, in the order
    ///   ``loadConversations(with:)`` gives them; empty when none was a request.
    func acceptRequests(with person: Fingerprint) throws -> [IncomingIDs] {
        let scope = MessageScope.person(person)
        let condition = scope.condition(on: "id")
        let accepted = try database.transaction {
            let requests = try database.query(
                """
                SELECT \(Rows.conversationColumns) FROM conversations WHERE \(condition.sql) AND is_request = 1
                ORDER BY id <> ?, id
                """,
                condition.values + [.text(scope.firstConversationID.description)],
                Rows.conversation
            )
            try database.run(
                "UPDATE conversations SET is_request = 0 WHERE \(condition.sql) AND is_request = 1", condition.values
            )
            return try requests.map { request in
                var conversation = request
                conversation.isRequest = false
                return (conversation: conversation, incoming: try loadIncomingMessageIDs(in: request.id))
            }
        }
        publish(accepted.map { .conversationSaved($0.conversation) })
        return accepted.map { $0.incoming }
    }

    /// Whether a conversation with `id` that the store doesn't hold starts as a request: one with a person does when
    /// the sender policy holds them as one, `isHeldAsRequest`, and no conversation with them is accepted.
    private func startsAsRequest(_ id: Conversation.ID, heldAsRequest isHeldAsRequest: Bool) throws -> Bool {
        guard isHeldAsRequest, let person = id.person else { return false }
        let condition = MessageScope.person(person).condition(on: "id")
        let accepted = try database.integer(
            "SELECT 1 FROM conversations WHERE \(condition.sql) AND is_request = 0 LIMIT 1", condition.values
        )
        return accepted == nil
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
