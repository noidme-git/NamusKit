import Foundation
import NamusKitIdentity
import NamusKitSync
import SQLite3

/// The store's tables, and how they're made and moved to later versions.
enum Schema {
    /// The version this kit writes, kept in the database's `user_version`.
    static let version: Int64 = 1

    /// Sets the database up: its settings, then its tables, made or checked.
    ///
    /// - Throws: ``MessagingError/unsupportedVersion`` for a database a newer version of the kit wrote.
    static func prepare(_ database: Database, isFile: Bool) throws {
        if isFile {
            try database.execute("PRAGMA journal_mode = WAL")
        }
        try database.execute("PRAGMA foreign_keys = ON; PRAGMA secure_delete = ON")
        let current = try database.integer("PRAGMA user_version") ?? 0
        guard current <= version else { throw MessagingError.unsupportedVersion }
        guard current < version else { return }
        try database.transaction {
            try database.execute(
                """
                CREATE TABLE conversations (
                    id TEXT PRIMARY KEY NOT NULL,
                    participants BLOB NOT NULL,
                    title TEXT,
                    is_muted INTEGER NOT NULL,
                    is_archived INTEGER NOT NULL
                );
                CREATE TABLE messages (
                    seq INTEGER PRIMARY KEY AUTOINCREMENT,
                    id TEXT NOT NULL UNIQUE,
                    conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
                    author BLOB NOT NULL,
                    is_outgoing INTEGER NOT NULL,
                    sent_ms INTEGER NOT NULL,
                    text TEXT NOT NULL,
                    attachments BLOB NOT NULL,
                    reply_to TEXT,
                    edit_ms INTEGER,
                    is_deleted INTEGER NOT NULL,
                    is_read INTEGER NOT NULL,
                    reactions BLOB NOT NULL,
                    delivery BLOB NOT NULL,
                    overall_state INTEGER
                );
                CREATE INDEX messages_by_date ON messages (conversation_id, sent_ms, seq);
                CREATE INDEX messages_by_sent_date ON messages (sent_ms);
                CREATE INDEX messages_unread ON messages (conversation_id)
                    WHERE is_outgoing = 0 AND is_read = 0 AND is_deleted = 0;
                CREATE INDEX messages_undelivered ON messages (overall_state) WHERE is_outgoing = 1;
                PRAGMA user_version = \(version);
                """
            )
        }
    }
}

/// How conversations and messages map to rows.
enum Rows {
    // MARK: Conversations

    static let conversationColumns = "id, participants, title, is_muted, is_archived"

    static func values(of conversation: Conversation) -> [Database.Value] {
        var participants = Data()
        for participant in conversation.participants {
            participants.append(participant.rawRepresentation)
        }
        return [
            .text(conversation.id.description),
            .blob(participants),
            conversation.title.map { .text($0) } ?? .null,
            .integer(conversation.isMuted ? 1 : 0),
            .integer(conversation.isArchived ? 1 : 0),
        ]
    }

    static func conversation(_ cursor: Database.Cursor) throws -> Conversation {
        guard let id = cursor.text(0).flatMap(Conversation.ID.init), let bytes = cursor.blob(1),
              bytes.count.isMultiple(of: participantByteCount)
        else { throw corrupt }
        var participants: [PublicIdentity] = []
        var offset = bytes.startIndex
        while offset < bytes.endIndex {
            let end = offset + participantByteCount
            guard let participant = try? PublicIdentity(rawRepresentation: bytes[offset ..< end]) else { throw corrupt }
            participants.append(participant)
            offset = end
        }
        var conversation: Conversation
        switch id {
        case .direct:
            guard let person = participants.first else { throw corrupt }
            conversation = Conversation(with: person)
        case .group(let group):
            conversation = Conversation(group: group, participants: participants)
        }
        conversation.title = cursor.text(2)
        conversation.isMuted = cursor.integer(3) != 0
        conversation.isArchived = cursor.integer(4) != 0
        return conversation
    }

    // MARK: Messages

    static let messageColumns = """
        id, conversation_id, author, is_outgoing, sent_ms, text, attachments, reply_to, edit_ms, is_deleted, is_read, \
        reactions, delivery, overall_state
        """
    static let messageColumnCount = 14
    static let messagePlaceholders = Array(repeating: "?", count: messageColumnCount).joined(separator: ", ")
    /// What an upsert changes: everything but the ID, so the row keeps its place.
    static let messageUpdates = messageColumns
        .split(separator: ",")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { $0 != "id" }
        .map { "\($0) = excluded.\($0)" }
        .joined(separator: ", ")

    static func values(of message: Message) -> [Database.Value] {
        let delivery = message.deliveryStates
            .sorted { $0.key < $1.key }
            .map { participant, state in
                var writer = RecordWriter()
                writer.append(1, participant.rawRepresentation)
                writer.append(2, UInt64(state.storageCode))
                return writer.encoded()
            }
        return [
            .text(message.id.rawValue),
            .text(message.conversationID.description),
            .blob(message.author.rawRepresentation),
            .integer(message.direction == .outgoing ? 1 : 0),
            .integer(message.sentDate.millisecondsSince1970),
            .text(message.body.text),
            .blob(RecordList.encode(message.body.attachments.map(\.encoded))),
            message.replyTo.map { .text($0.rawValue) } ?? .null,
            message.editDate.map { .integer($0.millisecondsSince1970) } ?? .null,
            .integer(message.isDeleted ? 1 : 0),
            .integer(message.isRead ? 1 : 0),
            .blob(RecordList.encode(message.reactions.map(\.encoded))),
            .blob(RecordList.encode(delivery)),
            message.deliveryState.map { .integer(Int64($0.storageCode)) } ?? .null,
        ]
    }

    static func message(_ cursor: Database.Cursor) throws -> Message {
        guard let id = cursor.text(0).flatMap(Message.ID.init(validating:)),
              let conversationID = cursor.text(1).flatMap(Conversation.ID.init),
              let author = cursor.blob(2).flatMap({ try? Fingerprint(rawRepresentation: $0) }),
              let attachmentBytes = cursor.blob(6),
              let reactionBytes = cursor.blob(11),
              let deliveryBytes = cursor.blob(12)
        else { throw corrupt }
        do {
            var deliveryStates: [Fingerprint: DeliveryState] = [:]
            for encoded in try RecordList.decode(deliveryBytes) {
                let reader = try RecordReader(encoded)
                guard let bytes = reader.data(1), let participant = try? Fingerprint(rawRepresentation: bytes),
                      let code = try reader.number(2), let state = DeliveryState(storageCode: Int(clamping: code))
                else { throw corrupt }
                deliveryStates[participant] = state
            }
            return Message(
                id: id,
                conversationID: conversationID,
                author: author,
                direction: cursor.integer(3) != 0 ? .outgoing : .incoming,
                sentDate: Date(millisecondsSince1970: cursor.integer(4)),
                body: Message.Body(
                    text: cursor.text(5) ?? "",
                    attachments: try RecordList.decode(attachmentBytes).map { data throws(MessagingError) in
                        try Attachment(encoded: data)
                    }
                ),
                replyTo: cursor.text(7).flatMap(Message.ID.init(validating:)),
                editDate: cursor.isNull(8) ? nil : Date(millisecondsSince1970: cursor.integer(8)),
                isDeleted: cursor.integer(9) != 0,
                reactions: try RecordList.decode(reactionBytes).map { data throws(MessagingError) in
                    try Reaction(encoded: data)
                },
                deliveryStates: deliveryStates,
                isRead: cursor.integer(10) != 0
            )
        } catch is MessagingError {
            throw corrupt
        }
    }

    // MARK: Internals

    /// The length of a participant's raw public identity.
    private static let participantByteCount = 65

    /// The error for a row that doesn't read: the database is damaged.
    private static var corrupt: MessagingError {
        .storageFailed(code: SQLITE_CORRUPT)
    }
}
