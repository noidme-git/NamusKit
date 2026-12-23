import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync
import SQLite3

/// The store's tables, and how they're made and moved to later versions.
enum Schema {
    /// The version this kit writes, kept in the database's `user_version`.
    static let version: Int64 = 3

    /// What SQLite's failure means to the store: ``CoreError/outOfSpace`` for a full disk, and
    /// ``MessagingError/storageFailed(code:)`` for the rest.
    static func error(for failure: SQLiteFailure) -> any Error {
        failure.primaryCode == SQLITE_FULL ? CoreError.outOfSpace : MessagingError.storageFailed(code: failure.code)
    }

    /// Sets the database up: its settings, then its tables, made, moved on to this version a step at a time, or
    /// checked.
    ///
    /// - Returns: The version the database had: 0 for a new one, whose tables this made.
    /// - Throws: ``MessagingError/unsupportedVersion`` for a database a newer version of the kit wrote.
    @discardableResult
    static func prepare(_ database: SQLiteDatabase<any Error>, isFile: Bool) throws -> Int64 {
        if isFile {
            try database.execute("PRAGMA journal_mode = WAL")
        }
        try database.execute("PRAGMA foreign_keys = ON; PRAGMA secure_delete = ON")
        let current = try database.integer("PRAGMA user_version") ?? 0
        guard current <= version else { throw MessagingError.unsupportedVersion }
        guard current < version else { return current }
        try database.transaction {
            let changes = current == 0 ? [tables] : Array(steps[Int(current - 1)...])
            try database.execute(changes.joined() + "PRAGMA user_version = \(version);")
        }
        return current
    }

    /// The tables and indexes of the current version.
    ///
    /// A message is unique by its conversation, its author and its ID, and its `part` holds its part's records, or
    /// NULL for none. `removed_messages` remembers messages removed lately, and `retention` the cutoff of each
    /// retention setting ("" for every conversation), so copies that arrive again stay out. A group's conversation
    /// keeps no members: its `participants` are empty. No conversation keeps a mute: the app's mute list owns those.
    private static let tables = """
        CREATE TABLE conversations (
            id TEXT PRIMARY KEY NOT NULL,
            participants BLOB NOT NULL,
            title TEXT,
            is_archived INTEGER NOT NULL,
            is_request INTEGER NOT NULL
        );
        CREATE TABLE messages (
            seq INTEGER PRIMARY KEY AUTOINCREMENT,
            id TEXT NOT NULL,
            conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
            author BLOB NOT NULL,
            is_outgoing INTEGER NOT NULL,
            sent_ms INTEGER NOT NULL,
            history_ms INTEGER NOT NULL,
            received_ms INTEGER NOT NULL,
            text TEXT NOT NULL,
            attachments BLOB NOT NULL,
            reply_to TEXT,
            edit_ms INTEGER,
            is_deleted INTEGER NOT NULL,
            is_read INTEGER NOT NULL,
            reactions BLOB NOT NULL,
            delivery BLOB NOT NULL,
            overall_state INTEGER,
            part BLOB,
            UNIQUE (conversation_id, author, id)
        );
        CREATE INDEX messages_by_id ON messages (id);
        CREATE INDEX messages_by_history ON messages (conversation_id, history_ms, seq);
        CREATE INDEX messages_by_arrival ON messages (received_ms);
        CREATE INDEX messages_unread ON messages (conversation_id)
            WHERE is_outgoing = 0 AND is_read = 0 AND is_deleted = 0;
        CREATE INDEX messages_undelivered ON messages (overall_state) WHERE is_outgoing = 1;
        CREATE TABLE removed_messages (
            conversation_id TEXT NOT NULL,
            author BLOB NOT NULL,
            id TEXT NOT NULL,
            removed_ms INTEGER NOT NULL,
            PRIMARY KEY (conversation_id, author, id)
        ) WITHOUT ROWID;
        CREATE INDEX removed_messages_by_date ON removed_messages (removed_ms);
        CREATE TABLE retention (
            scope TEXT PRIMARY KEY NOT NULL,
            kept_since_ms INTEGER NOT NULL
        ) WITHOUT ROWID;
        """

    /// The steps that move a database a version on, in order: the first moves version 1 to 2. Each moves the data
    /// along, so ``tables`` and the last step always agree.
    private static let steps = [
        // Version 2: a message is filed by its history date and kept by its arrival, which for a message stored before
        // both were known are its sent date. A group's members come from the messenger's membership, and a
        // conversation's mute from the app's mute list.
        """
        ALTER TABLE messages ADD COLUMN history_ms INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE messages ADD COLUMN received_ms INTEGER NOT NULL DEFAULT 0;
        UPDATE messages SET history_ms = sent_ms, received_ms = sent_ms;
        DROP INDEX messages_by_date;
        DROP INDEX messages_by_sent_date;
        CREATE INDEX messages_by_history ON messages (conversation_id, history_ms, seq);
        CREATE INDEX messages_by_arrival ON messages (received_ms);
        UPDATE conversations SET participants = x'' WHERE id LIKE 'group:%';
        ALTER TABLE conversations DROP COLUMN is_muted;
        """,
        // Version 3: a message may carry a part, which none stored before did.
        """
        ALTER TABLE messages ADD COLUMN part BLOB;
        """
    ]
}

/// How conversations and messages map to rows.
enum Rows {
    // MARK: Conversations

    static let conversationColumns = "id, participants, title, is_archived, is_request"
    static let conversationColumnCount: Int32 = 5

    /// A conversation's row. Its `participants` column holds the person of a conversation with one person, about a
    /// subject or not, and nothing for a group's, whose members come from the messenger's membership.
    static func values(of conversation: Conversation) -> [SQLiteValue] {
        [
            .text(conversation.id.description),
            .blob(conversation.person?.rawRepresentation ?? Data()),
            conversation.title.map { .text($0) } ?? .null,
            .integer(conversation.isArchived ? 1 : 0),
            .integer(conversation.isRequest ? 1 : 0)
        ]
    }

    /// The conversation a row holds. What a group's row kept of its members, before they came from the membership,
    /// is ignored.
    static func conversation(_ cursor: SQLiteRow) throws -> Conversation {
        guard let id = cursor.text(0).flatMap(Conversation.ID.init) else { throw corrupt }
        var conversation: Conversation
        switch id {
        case .direct(let fingerprint), .about(_, let fingerprint):
            guard let bytes = cursor.blob(1), let person = try? PublicIdentity(rawRepresentation: bytes),
                  person.fingerprint == fingerprint
            else { throw corrupt }
            conversation = Conversation(with: person, about: id.subject, isRequest: cursor.integer(4) != 0)
        case .group(let group):
            conversation = Conversation(group: group)
        }
        conversation.title = cursor.text(2)
        conversation.isArchived = cursor.integer(3) != 0
        return conversation
    }

    // MARK: Messages

    static let messageColumns = """
        id, conversation_id, author, is_outgoing, sent_ms, text, attachments, reply_to, edit_ms, is_deleted, is_read, \
        reactions, delivery, overall_state, history_ms, received_ms, part
        """
    static let messageColumnCount = 17
    static let messagePlaceholders = Array(repeating: "?", count: messageColumnCount).joined(separator: ", ")
    /// What an upsert changes: everything but the ID, so the row keeps its place.
    static let messageUpdates = messageColumns
        .split(separator: ",")
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { $0 != "id" }
        .map { "\($0) = excluded.\($0)" }
        .joined(separator: ", ")

    /// The columns ``key(_:)`` reads, in its order.
    static let keyColumns = "conversation_id, author, id"

    /// The key of the message a row of ``keyColumns`` names, or nil for a row that doesn't read as one.
    static func key(_ cursor: SQLiteRow) -> Message.Key? {
        guard let conversationID = cursor.text(0).flatMap(Conversation.ID.init),
              let author = cursor.blob(1).flatMap({ try? Fingerprint(rawRepresentation: $0) }),
              let id = cursor.text(2).flatMap(Message.ID.init(rawValue:))
        else { return nil }
        return Message.Key(conversationID: conversationID, author: author, id: id)
    }

    static func values(of message: Message) -> [SQLiteValue] {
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
            message.inReplyTo.map { .text($0.rawValue) } ?? .null,
            message.editDate.map { .integer($0.millisecondsSince1970) } ?? .null,
            .integer(message.isDeleted ? 1 : 0),
            .integer(message.isRead ? 1 : 0),
            .blob(RecordList.encode(message.reactions.map(\.encoded) + message.reactionRemovals.sorted {
                $0.key < $1.key
            }.map { Reaction(author: $0.key, emoji: "", date: $0.value).encoded })),
            .blob(RecordList.encode(delivery)),
            message.deliveryState.map { .integer(Int64($0.storageCode)) } ?? .null,
            .integer(message.historyDate.millisecondsSince1970),
            .integer(message.receivedDate.millisecondsSince1970),
            message.body.part.map { .blob($0.encoded) } ?? .null
        ]
    }

    static func message(_ cursor: SQLiteRow) throws -> Message {
        try message(cursor, from: 0)
    }

    /// Reads a message from the columns of ``messageColumns`` that start at `first`, as after a conversation's.
    static func message(_ cursor: SQLiteRow, from first: Int32) throws -> Message {
        let cursor = cursor.columns(from: first)
        guard let id = cursor.text(0).flatMap(Message.ID.init(rawValue:)),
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
                guard let bytes = try reader.data(1), let participant = try? Fingerprint(rawRepresentation: bytes),
                      let code = try reader.number(2), let state = DeliveryState(storageCode: Int(clamping: code))
                else { throw corrupt }
                deliveryStates[participant] = state
            }
            // A reaction with no emoji records when its author took theirs back.
            let reactions = try RecordList.decode(reactionBytes).map { data throws(MessagingError) in
                try Reaction(encoded: data)
            }
            var message = Message(
                id: id,
                conversationID: conversationID,
                author: author,
                direction: cursor.integer(3) != 0 ? .outgoing : .incoming,
                sentDate: Date(millisecondsSince1970: cursor.integer(4)),
                historyDate: Date(millisecondsSince1970: cursor.integer(14)),
                receivedDate: Date(millisecondsSince1970: cursor.integer(15)),
                body: Message.Body(
                    text: cursor.text(5) ?? "",
                    attachments: try RecordList.decode(attachmentBytes).map { data throws(MessagingError) in
                        try Message.Attachment(encoded: data)
                    },
                    part: try cursor.blob(16).map { data throws(MessagingError) in try Message.Part(encoded: data) }
                ),
                inReplyTo: cursor.text(7).flatMap(Message.ID.init(rawValue:)),
                editDate: cursor.isNull(8) ? nil : Date(millisecondsSince1970: cursor.integer(8)),
                isDeleted: cursor.integer(9) != 0,
                reactions: reactions.filter { !$0.emoji.isEmpty },
                deliveryStates: deliveryStates,
                isRead: cursor.integer(10) != 0
            )
            for removal in reactions where removal.emoji.isEmpty {
                message.reactionRemovals[removal.author] = removal.date
            }
            return message
        } catch is MessagingError {
            throw corrupt
        }
    }

    // MARK: Internals

    /// The error for a row that doesn't read: the database is damaged.
    private static var corrupt: MessagingError {
        .storageFailed(code: SQLITE_CORRUPT)
    }
}
