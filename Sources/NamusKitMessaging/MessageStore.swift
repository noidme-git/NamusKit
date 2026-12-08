import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync

/// Keeps conversations and their messages on the device: history by date, unread counts, receipts, retention, and
/// streams of changes for screens and for a search index.
///
/// The store is an SQLite database, through the system's SQLite. A history grows to many thousands of messages, and
/// what a chat app asks of it most, a page of a conversation by date, an unread count, one message's delivery state,
/// every message older than a date, is what an indexed table answers without reading the rest; a store of whole files
/// would read and rewrite a conversation's file for each message that arrives. Deleted rows are overwritten on disk,
/// so a deleted message doesn't linger in free pages. The database works on a thread of its own, so its file reads
/// and writes never hold up the threads Swift's tasks share.
///
/// ```swift
/// let store = try MessageStore(location: .file(.applicationSupportDirectory.appending(path: "messages.sqlite")))
/// let page = try await store.loadMessages(in: conversation.id, limit: 50)
/// for await summaries in await store.summaryUpdates() {
///     inbox.show(summaries)
/// }
/// ```
///
/// A message is kept by its conversation, its author and its ID, since its author picks the ID: someone else using
/// the same ID never replaces it. Where a method takes only an ID and more than one message has it, which only a
/// misbehaving sender causes, it means this device's own message, or else the one stored first.
///
/// History is ordered by each message's ``Message/sentDate``, and messages sent at the same moment by the order they
/// were added. Pages come oldest first. A ``Messenger`` adds what it sends and receives; an app can also save and
/// load messages directly, as to import history. A message removed from the store stays out: a copy that arrives
/// again later, or one older than the retention cutoff, isn't added back. For a data wipe, add the store's step with
/// ``register(into:)``.
public actor MessageStore {
    /// Where a store keeps its database.
    public enum Location: Sendable, Hashable {
        /// In the SQLite file at this URL, created if needed, with the files SQLite keeps beside it.
        ///
        /// SQLite gives the file, and the journal files beside it, the data protection `protection` names, so the
        /// messages are unreadable while the device is locked as that class says. The default keeps them until the
        /// first unlock after a restart, which lets messages arrive in the background; ``FileProtectionType/complete``
        /// is stricter, and nil leaves the files as their directory makes them. Keep the file out of backups if the
        /// app's privacy promises call for it.
        case file(URL, protection: FileProtectionType? = .completeUntilFirstUserAuthentication)
        /// In memory, gone when the store is released: for tests and previews.
        case inMemory
    }

    let database: Database
    let log: Log
    let now: @Sendable () -> Date
    /// A name for the store's step in a data wipe, unique to its file.
    let wipeID: String
    /// The thread the database works on.
    private let queue: DispatchSerialQueue

    var lastSubscriberID = 0
    var changeSubscribers: [Int: ChangeSubscriber] = [:]
    var summarySubscribers: [Int: SummarySubscriber] = [:]
    /// Whether the lists of conversations are to be sent again once the current work is done.
    var isSummaryRefreshScheduled = false

    /// How long the store remembers a message it removed, so a copy that arrives again stays out: longer than a
    /// sender's outbox keeps trying, and than servers keep what they hold for a device.
    static let removalMemory: TimeInterval = 30 * 86_400

    /// The executor the store's work runs on: a serial queue of its own.
    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    /// Opens a store, creating its database if needed.
    ///
    /// - Parameters:
    ///   - location: Where the database is: a file, or memory.
    ///   - now: The clock removals are dated by, to forget them once copies can't arrive any more.
    ///   - log: Where the store writes what goes wrong, under its own category, with identifiers redacted.
    /// - Throws: ``MessagingError/storageFailed(code:)`` when the database can't be opened or set up, and
    ///   ``MessagingError/unsupportedVersion`` when a newer version of this kit wrote it.
    public init(location: Location, now: @escaping @Sendable () -> Date = { Date() }, log: Log = .disabled) throws {
        var log = log
        log.category = "messages"
        self.log = log
        self.now = now
        queue = DispatchSerialQueue(label: "messages")
        switch location {
        case .file(let url, let protection):
            let path = url.standardizedFileURL.path(percentEncoded: false)
            database = try Database(path: path, protection: protection)
            wipeID = "messages:\(path)"
        case .inMemory:
            database = try Database(path: ":memory:")
            wipeID = "messages:memory:\(UUID().uuidString)"
        }
        try Schema.prepare(database, isFile: location != .inMemory)
    }

    // MARK: Conversations

    /// Adds a conversation, or saves changes to one the store holds, such as its title, participants or flags.
    ///
    /// - Throws: ``MessagingError/invalidConversation`` for a conversation that isn't well formed: one with a person
    ///   must hold exactly that person, and a group's needs a valid identifier, no participant twice, and can't be a
    ///   request.
    public func save(_ conversation: Conversation) throws {
        guard conversation.isValid else { throw MessagingError.invalidConversation }
        try database.run(
            """
            INSERT INTO conversations (\(Rows.conversationColumns)) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET participants = excluded.participants, title = excluded.title,
                is_muted = excluded.is_muted, is_archived = excluded.is_archived, is_request = excluded.is_request
            """,
            Rows.values(of: conversation)
        )
        publish([.conversationSaved(conversation)])
    }

    /// The conversation with `id`, or nil when the store holds none.
    public func loadConversation(_ id: Conversation.ID) throws -> Conversation? {
        try database.query(
            "SELECT \(Rows.conversationColumns) FROM conversations WHERE id = ?",
            [.text(id.description)],
            Rows.conversation
        ).first
    }

    /// Every conversation as a list shows it, the most recently active first: by the sent date of each one's latest
    /// message, then those without messages, the most recently added first.
    ///
    /// - Parameter includingArchived: Whether to list archived conversations too; true by default.
    public func loadSummaries(includingArchived: Bool = true) throws -> [ConversationSummary] {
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
                SELECT l.seq FROM messages l WHERE l.conversation_id = c.id ORDER BY l.sent_ms DESC, l.seq DESC LIMIT 1
            )
            WHERE ? OR c.is_archived = 0
            ORDER BY m.seq IS NULL, m.sent_ms DESC, c.rowid DESC
            """,
            [.integer(includingArchived ? 1 : 0)]
        ) { cursor in
            let unreadColumn = Rows.conversationColumnCount
            let firstMessageColumn = unreadColumn + 1
            return ConversationSummary(
                conversation: try Rows.conversation(cursor),
                lastMessage: cursor.isNull(firstMessageColumn) ? nil : try Rows.message(cursor, from: firstMessageColumn),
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
        let removed = try database.transaction {
            let ids = try remember(removalsWhere: "conversation_id = ?", [.text(id.description)])
            try database.run("DELETE FROM messages WHERE conversation_id = ?", [.text(id.description)])
            try database.run("DELETE FROM conversations WHERE id = ?", [.text(id.description)])
            return (ids.map(\.id), database.changeCount > 0)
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

    // MARK: Messages

    /// Adds a message, unless the store holds it already, or removed it: a copy that arrived twice, or after its
    /// message was removed or fell to retention, is dropped.
    ///
    /// - Returns: Whether the message was added: false when the store holds one with its conversation, author and ID
    ///   already, or removed it.
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no conversation for it.
    @discardableResult
    public func add(_ message: Message) throws -> Bool {
        try requireConversation(message.conversationID)
        guard try !wasRemoved(message) else { return false }
        try database.run(
            """
            INSERT INTO messages (\(Rows.messageColumns)) VALUES (\(Rows.messagePlaceholders))
            ON CONFLICT(conversation_id, author, id) DO NOTHING
            """,
            Rows.values(of: message)
        )
        guard database.changeCount > 0 else { return false }
        publish([.messagesSaved([message], in: message.conversationID)])
        return true
    }

    /// Saves a message: adds it, or replaces the one with its conversation, author and ID, which keeps its place
    /// among messages sent at the same moment.
    ///
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no conversation for it.
    public func save(_ message: Message) throws {
        try requireConversation(message.conversationID)
        try write(message)
        publish([.messagesSaved([message], in: message.conversationID)])
    }

    /// The message with `id`, or nil when the store holds none.
    ///
    /// When more than one author used `id`, it's this device's own message, or else the one stored first.
    public func loadMessage(_ id: Message.ID) throws -> Message? {
        try loadMessage(id, in: nil, by: nil)
    }

    /// The messages with these IDs that the store holds, in history order, as for the results of a search.
    public func loadMessages(_ ids: some Sequence<Message.ID>) throws -> [Message] {
        var found: [(sequence: Int64, message: Message)] = []
        for id in Set(ids) {
            let rows = try database.query(
                "SELECT \(Rows.messageColumns), seq FROM messages WHERE id = ?",
                [.text(id.rawValue)]
            ) { (sequence: $0.integer(Int32(Rows.messageColumnCount)), message: try Rows.message($0)) }
            found += rows
        }
        return found.sorted { lhs, rhs in
            lhs.message.sentDate != rhs.message.sentDate
                ? lhs.message.sentDate < rhs.message.sentDate
                : lhs.sequence < rhs.sequence
        }.map(\.message)
    }

    /// Removes a message from this device, the one ``loadMessage(_:)`` returns. Does nothing when the store holds
    /// none with `id`.
    ///
    /// The message stays out: a copy that arrives again isn't added back. The outbox is left alone, so a message sent
    /// from here that hasn't reached everyone still goes; ``Messenger/removeMessage(_:)`` takes it out too. To
    /// delete a message for everyone, use ``Messenger/delete(_:)``.
    public func removeMessage(_ id: Message.ID) throws {
        guard let message = try loadMessage(id) else { return }
        try removeMessage(message)
    }

    // MARK: For the messenger

    /// The message with `id`, in `conversationID` and by `author` when they're given, or nil when the store holds
    /// none. Of several, this device's own comes first, then the one stored first.
    func loadMessage(_ id: Message.ID, in conversationID: Conversation.ID?, by author: Fingerprint?) throws -> Message? {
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

    /// Removes `message`, and remembers that it did.
    func removeMessage(_ message: Message) throws {
        let values: [Database.Value] = [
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
    func loadOrAdd(_ conversation: Conversation) throws -> Conversation {
        if let existing = try loadConversation(conversation.id) {
            return existing
        }
        try save(conversation)
        return conversation
    }

    /// The outgoing messages that haven't reached every participant, oldest first: in one conversation or all, and
    /// sent before a date or at any time.
    func loadUndeliveredMessages(
        in conversationID: Conversation.ID? = nil,
        sentBefore date: Date? = nil
    ) throws -> [Message] {
        try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages
            WHERE is_outgoing = 1 AND overall_state < ?1 AND (?2 IS NULL OR conversation_id = ?2)
                AND (?3 IS NULL OR sent_ms < ?3)
            ORDER BY sent_ms, seq
            """,
            [
                .integer(Int64(DeliveryState.delivered.storageCode)),
                conversationID.map { .text($0.description) } ?? .null,
                date.map { .integer($0.millisecondsSince1970) } ?? .null
            ],
            Rows.message
        )
    }

    /// The IDs of the incoming messages in a conversation, oldest first.
    func loadIncomingMessageIDs(in conversationID: Conversation.ID) throws -> [Message.ID] {
        try database.query(
            "SELECT id FROM messages WHERE conversation_id = ? AND is_outgoing = 0 ORDER BY sent_ms, seq",
            [.text(conversationID.description)]
        ) { Message.ID(rawValue: $0.text(0) ?? "") }.compactMap { $0 }
    }

    /// Whether the store removed the message `author` sent with `id` in `conversationID`, or would drop it by
    /// retention for being sent at `sentDate`.
    func wasRemoved(
        _ id: Message.ID,
        in conversationID: Conversation.ID,
        by author: Fingerprint,
        sentDate: Date
    ) throws -> Bool {
        let removed = try database.integer(
            "SELECT 1 FROM removed_messages WHERE conversation_id = ? AND author = ? AND id = ?",
            [.text(conversationID.description), .blob(author.rawRepresentation), .text(id.rawValue)]
        )
        guard removed == nil else { return true }
        let keptSince = try database.integer(
            "SELECT max(kept_since_ms) FROM retention WHERE scope IN ('', ?)",
            [.text(conversationID.description)]
        )
        return keptSince.map { sentDate.millisecondsSince1970 < $0 } ?? false
    }

    // MARK: Internals

    func requireConversation(_ id: Conversation.ID) throws {
        let exists = try database.integer("SELECT 1 FROM conversations WHERE id = ?", [.text(id.description)])
        guard exists != nil else { throw MessagingError.conversationNotFound }
    }

    private func wasRemoved(_ message: Message) throws -> Bool {
        try wasRemoved(message.id, in: message.conversationID, by: message.author, sentDate: message.sentDate)
    }

    private func write(_ message: Message) throws {
        try database.run(
            """
            INSERT INTO messages (\(Rows.messageColumns)) VALUES (\(Rows.messagePlaceholders))
            ON CONFLICT(conversation_id, author, id) DO UPDATE SET \(Rows.messageUpdates)
            """,
            Rows.values(of: message)
        )
    }

    /// Remembers the removal of the messages that `condition` selects, before they're deleted, and forgets removals
    /// too old to matter. Run it inside the transaction that deletes them.
    ///
    /// - Returns: The messages' IDs and conversations, in history order.
    func remember(
        removalsWhere condition: String,
        _ values: [Database.Value]
    ) throws -> [(id: Message.ID, conversationID: Conversation.ID)] {
        let removed = try database.query(
            "SELECT id, conversation_id FROM messages WHERE \(condition) ORDER BY sent_ms, seq",
            values
        ) { cursor in (cursor.text(0).flatMap(Message.ID.init(rawValue:)), cursor.text(1).flatMap(Conversation.ID.init)) }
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
    private func rememberRemoval(_ values: [Database.Value]) throws {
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

    /// Where `message` is in its conversation's history: this device's own message with its ID, or else the one
    /// stored first.
    func position(
        of message: Message.ID,
        in conversationID: Conversation.ID
    ) throws -> (sentMilliseconds: Int64, sequence: Int64) {
        let rows = try database.query(
            """
            SELECT sent_ms, seq FROM messages WHERE id = ? AND conversation_id = ?
            ORDER BY is_outgoing DESC, seq LIMIT 1
            """,
            [.text(message.rawValue), .text(conversationID.description)]
        ) { ($0.integer(0), $0.integer(1)) }
        guard let position = rows.first else { throw MessagingError.messageNotFound }
        return position
    }
}
