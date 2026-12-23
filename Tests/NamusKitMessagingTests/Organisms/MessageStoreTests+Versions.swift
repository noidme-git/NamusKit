import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

// MARK: Versions

extension MessageStoreTests {
    @Test func migratesVersion1() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "messages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "messages.sqlite")
        let chat = Conversation(with: ana)
        let team = Conversation(group: "team")
        try Self.writeVersion1(at: url, chat: chat, team: team, author: ana.fingerprint)
        now.advance(by: 60)

        let store = try MessageStore(location: .file(url), now: now.closure)

        // Each message's dates are its sent date, as the best known; the history keeps its order, ties too.
        let history = try await store.loadMessages(in: chat.id, limit: 10)
        #expect(history.map(\.body.text) == ["first", "second", "tie"])
        #expect(history.allSatisfy { $0.historyDate == $0.sentDate && $0.receivedDate == $0.sentDate })
        // A group's row lets go of the members it kept, and no row keeps a mute: the app's mute list owns those.
        #expect(try await store.storedParticipants(of: team.id) == Data())
        #expect(try await store.conversationColumns() == Self.conversationColumns)
        #expect(try await store.loadConversation(team.id) == team)
        // What comes next is filed after them, and retention goes by arrival.
        let late = try #require(try await store.add(storedMessage("late", in: chat.id, author: ana.fingerprint)))
        #expect(late.historyDate == at(2))
        #expect(try await store.removeMessages(before: at(30)) == 3)
        #expect(try await store.loadMessages(in: chat.id, limit: 10).map(\.body.text) == ["late"])
    }

    @Test func aNewDatabaseKeepsNoMute() async throws {
        let store = try MessageStore(location: .inMemory, now: now.closure)

        #expect(try await store.conversationColumns() == Self.conversationColumns)
    }

    /// The columns of the conversations table, in order, from version 2 on.
    private static let conversationColumns = ["id", "participants", "title", "is_archived", "is_request"]

    @Test func migratesVersion2() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "messages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "messages.sqlite")
        let chat = Conversation(with: ana)
        try Self.writeVersion2(at: url, chat: chat, author: ana.fingerprint)
        now.advance(by: 60)

        let store = try MessageStore(location: .file(url), now: now.closure)

        // What version 2 kept reads as it did, with no part.
        let kept = try #require(try await store.loadMessages(in: chat.id, limit: 10).first)
        #expect(kept.body == Message.Body(text: "kept"))
        #expect(kept.historyDate == at(2))
        #expect(kept.receivedDate == at(3))
        // A part is kept from now on.
        let part = Message.Part.offer(5)
        var offer = storedMessage("Offered 500", in: chat.id, author: ana.fingerprint, sentAt: 60)
        offer.body.part = part
        try await store.add(offer)
        #expect(try await store.loadMessage(offer.key)?.body.part == part)
    }

    /// Writes a database as version 2 of the store wrote it: one message, with its history and arrival dates and no
    /// part.
    private static func writeVersion2(at url: URL, chat: Conversation, author: Fingerprint) throws {
        let database = try SQLiteDatabase<any Error>(path: url.path(percentEncoded: false)) { $0 }
        try database.execute(version1Tables + version2Step)
        try database.run(
            "INSERT INTO conversations VALUES (?, ?, NULL, 0, 0)",
            [.text(chat.id.description), .blob(chat.person?.rawRepresentation ?? Data())]
        )
        try database.run(
            """
            INSERT INTO messages (id, conversation_id, author, is_outgoing, sent_ms, history_ms, received_ms, text, \
            attachments, is_deleted, is_read, reactions, delivery) VALUES (?, ?, ?, 0, ?, ?, ?, ?, x'', 0, 0, x'', x'')
            """,
            [
                .text("kept"), .text(chat.id.description), .blob(author.rawRepresentation),
                .integer(at(1).millisecondsSince1970), .integer(at(2).millisecondsSince1970),
                .integer(at(3).millisecondsSince1970), .text("kept")
            ]
        )
        try database.execute("PRAGMA user_version = 2")
    }

    /// What version 2 changed in version 1's tables, as its step did.
    private static let version2Step = """
        ALTER TABLE messages ADD COLUMN history_ms INTEGER NOT NULL DEFAULT 0;
        ALTER TABLE messages ADD COLUMN received_ms INTEGER NOT NULL DEFAULT 0;
        DROP INDEX messages_by_date;
        DROP INDEX messages_by_sent_date;
        CREATE INDEX messages_by_history ON messages (conversation_id, history_ms, seq);
        CREATE INDEX messages_by_arrival ON messages (received_ms);
        ALTER TABLE conversations DROP COLUMN is_muted;
        """

    /// Writes a database as version 1 of the store wrote it: messages with no history or arrival dates, and a
    /// group's row that keeps its members.
    private static func writeVersion1(at url: URL, chat: Conversation, team: Conversation, author: Fingerprint) throws {
        let database = try SQLiteDatabase<any Error>(path: url.path(percentEncoded: false)) { $0 }
        try database.execute(version1Tables)
        for (conversation, participants) in [(chat, chat.person?.rawRepresentation), (team, Data([1, 2, 3]))] {
            try database.run(
                "INSERT INTO conversations VALUES (?, ?, NULL, 0, 0, 0)",
                [.text(conversation.id.description), .blob(participants ?? Data())]
            )
        }
        for (text, second) in [("first", 1.0), ("second", 2.0), ("tie", 2.0)] {
            try database.run(
                """
                INSERT INTO messages (id, conversation_id, author, is_outgoing, sent_ms, text, attachments, \
                is_deleted, is_read, reactions, delivery) VALUES (?, ?, ?, 0, ?, ?, x'', 0, 0, x'', x'')
                """,
                [
                    .text(text), .text(chat.id.description), .blob(author.rawRepresentation),
                    .integer(at(second).millisecondsSince1970), .text(text)
                ]
            )
        }
        try database.execute("PRAGMA user_version = 1")
    }

    /// The tables and indexes of version 1, as it made them.
    private static let version1Tables = """
        CREATE TABLE conversations (
            id TEXT PRIMARY KEY NOT NULL,
            participants BLOB NOT NULL,
            title TEXT,
            is_muted INTEGER NOT NULL,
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
            text TEXT NOT NULL,
            attachments BLOB NOT NULL,
            reply_to TEXT,
            edit_ms INTEGER,
            is_deleted INTEGER NOT NULL,
            is_read INTEGER NOT NULL,
            reactions BLOB NOT NULL,
            delivery BLOB NOT NULL,
            overall_state INTEGER,
            UNIQUE (conversation_id, author, id)
        );
        CREATE INDEX messages_by_id ON messages (id);
        CREATE INDEX messages_by_date ON messages (conversation_id, sent_ms, seq);
        CREATE INDEX messages_by_sent_date ON messages (sent_ms);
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
}
