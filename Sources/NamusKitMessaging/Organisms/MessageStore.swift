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
/// again later, or one older than the retention cutoff, isn't added back, and nor is a message sent more than 30 days
/// before it's added, which the store couldn't tell from one it removed. For a data wipe, add the store's step with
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
        ///
        /// An app and its extensions may each open a store on the same file, such as one in an app group's
        /// container: SQLite's locks keep their writes apart, and a call waits up to two seconds for another's write
        /// before it throws ``MessagingError/storageFailed(code:)`` with SQLite's busy code.
        case file(URL, protection: FileProtectionType? = .completeUntilFirstUserAuthentication)
        /// In memory, gone when the store is released: for tests and previews.
        case inMemory
    }

    let database: SQLiteDatabase<any Error>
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
    /// sender's outbox keeps trying, and than servers keep what they hold for a device. It's also how old a message
    /// ``add(_:)`` takes at most, as the store can't tell an older one from one it removed and forgot.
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
    ///   - log: Where the store writes what it reads, keeps and removes, and what goes wrong, under
    ///     "messaging.store", with identifiers redacted and never a message's text or a file's path.
    /// - Throws: ``MessagingError/storageFailed(code:)`` when the database can't be opened or set up, and
    ///   ``MessagingError/unsupportedVersion`` when a newer version of this kit wrote it.
    public init(location: Location, now: @escaping @Sendable () -> Date = { Date() }, log: Log = .disabled) throws {
        var log = log
        log.category = "messaging.store"
        self.log = log
        self.now = now
        queue = DispatchSerialQueue(label: "messages")
        let place = location == .inMemory ? "memory" : "a file"
        do {
            switch location {
            case .file(let url, let protection):
                let path = url.standardizedFileURL.path(percentEncoded: false)
                database = try SQLiteDatabase(path: path, protection: protection, failure: Schema.error(for:))
                wipeID = "messages:\(path)"
            case .inMemory:
                database = try SQLiteDatabase(path: ":memory:", failure: Schema.error(for:))
                wipeID = "messages:memory:\(UUID().uuidString)"
            }
            let isNew = try Schema.prepare(database, isFile: location != .inMemory)
            log.info("Opened \(public: isNew ? "a new" : "the") history in \(public: place)")
        } catch {
            log.error("Couldn't open the history in \(public: place): \(error)")
            throw error
        }
    }

    // MARK: Conversations

    /// Adds a conversation, or saves changes to one the store holds, such as its title, participants or flags.
    ///
    /// - Throws: ``MessagingError/invalidConversation`` for a conversation that isn't well formed: one with a person
    ///   must hold exactly that person, and a group's needs a valid identifier, no participant twice, and can't be a
    ///   request.
    public func save(_ conversation: Conversation) throws {
        try log.recordingFailure(to: "save conversation", conversation.id) {
            guard conversation.isValid else { throw MessagingError.invalidConversation }
            try database.run(
                """
                INSERT INTO conversations (\(Rows.conversationColumns)) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET participants = excluded.participants, title = excluded.title,
                    is_muted = excluded.is_muted, is_archived = excluded.is_archived, is_request = excluded.is_request
                """,
                Rows.values(of: conversation)
            )
        }
        log.debug("""
            Saved conversation \(redacted: conversation.id): \(conversation.participants.count) participants, muted \
            \(conversation.isMuted), archived \(conversation.isArchived), a request \(conversation.isRequest)
            """)
        publish([.conversationSaved(conversation)])
    }

    /// The conversation with `id`, or nil when the store holds none.
    public func loadConversation(_ id: Conversation.ID) throws -> Conversation? {
        let conversation = try log.recordingFailure(to: "load conversation", id) {
            try database.query(
                "SELECT \(Rows.conversationColumns) FROM conversations WHERE id = ?",
                [.text(id.description)],
                Rows.conversation
            ).first
        }
        log.debug("Loaded conversation \(redacted: id): found \(conversation != nil)")
        return conversation
    }

    /// Every conversation as a list shows it, the most recently active first: by the sent date of each one's latest
    /// message, then those without messages, the most recently added first.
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
                SELECT l.seq FROM messages l WHERE l.conversation_id = c.id ORDER BY l.sent_ms DESC, l.seq DESC LIMIT 1
            )
            WHERE ? OR c.is_archived = 0
            ORDER BY m.seq IS NULL, m.sent_ms DESC, c.rowid DESC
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
                let ids = try remember(removalsWhere: "conversation_id = ?", [.text(id.description)])
                try database.run("DELETE FROM messages WHERE conversation_id = ?", [.text(id.description)])
                try database.run("DELETE FROM conversations WHERE id = ?", [.text(id.description)])
                return (ids.map(\.id), database.changeCount > 0)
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

    // MARK: Messages

    /// Adds a message, unless the store holds it already, or removed it: a copy that arrived twice, or after its
    /// message was removed or fell to retention, is dropped. So is a message sent more than 30 days ago: the store
    /// remembers removals that long, so it can't tell an older one from a copy of one it removed. To import older
    /// history, use ``save(_:)-(Message)``.
    ///
    /// - Returns: Whether the message was added: false when the store holds one with its conversation, author and ID
    ///   already, removed it, or it's too old to tell.
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no conversation for it.
    @discardableResult
    public func add(_ message: Message) throws -> Bool {
        let id = message.id
        let conversationID = message.conversationID
        let isAdded = try log.recordingFailure(to: "add message", id) {
            try requireConversation(conversationID)
            let exclusion = try exclusion(
                of: id, in: conversationID, by: message.author, sentNoLaterThan: message.sentDate
            )
            guard exclusion == nil else {
                log.debug("Message \(redacted: id) was removed here, past retention or too old to tell: it stays out")
                return false
            }
            try database.run(
                """
                INSERT INTO messages (\(Rows.messageColumns)) VALUES (\(Rows.messagePlaceholders))
                ON CONFLICT(conversation_id, author, id) DO NOTHING
                """,
                Rows.values(of: message)
            )
            guard database.changeCount > 0 else {
                log.debug("Message \(redacted: id) is here already: the copy is dropped")
                return false
            }
            return true
        }
        guard isAdded else { return false }
        log.debug("Added message \(redacted: id) to \(redacted: conversationID)")
        publish([.messagesSaved([message], in: conversationID)])
        return true
    }

    /// Saves a message: adds it, or replaces the one with its conversation, author and ID, which keeps its place
    /// among messages sent at the same moment.
    ///
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no conversation for it.
    public func save(_ message: Message) throws {
        try log.recordingFailure(to: "save message", message.id) {
            try requireConversation(message.conversationID)
            try write(message)
        }
        log.debug("Saved message \(redacted: message.id) in \(redacted: message.conversationID)")
        publish([.messagesSaved([message], in: message.conversationID)])
    }

    /// The message with `id`, or nil when the store holds none.
    ///
    /// When more than one author used `id`, it's this device's own message, or else the one stored first.
    public func loadMessage(_ id: Message.ID) throws -> Message? {
        let message = try log.recordingFailure(to: "load message", id) {
            try loadMessage(id, in: nil, by: nil)
        }
        log.debug("Loaded message \(redacted: id): found \(message != nil)")
        return message
    }

    /// The messages with these IDs that the store holds, in history order, as for the results of a search.
    public func loadMessages(_ ids: some Sequence<Message.ID>) throws -> [Message] {
        let wanted = Set(ids)
        var found: [(sequence: Int64, message: Message)] = []
        try log.recordingFailure(to: "load messages") {
            for id in wanted {
                let rows = try database.query(
                    "SELECT \(Rows.messageColumns), seq FROM messages WHERE id = ?",
                    [.text(id.rawValue)]
                ) { (sequence: $0.integer(Int32(Rows.messageColumnCount)), message: try Rows.message($0)) }
                found += rows
            }
        }
        log.debug("Loaded \(found.count) messages for \(wanted.count) identifiers")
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
        guard let message = try loadMessage(id) else {
            log.debug("Held no message \(redacted: id): nothing removed")
            return
        }
        try log.recordingFailure(to: "remove message", id) {
            try removeMessage(message)
        }
        log.info("Removed message \(redacted: id) from \(redacted: message.conversationID)")
    }

    // MARK: Internals

    func requireConversation(_ id: Conversation.ID) throws {
        let exists = try database.integer("SELECT 1 FROM conversations WHERE id = ?", [.text(id.description)])
        guard exists != nil else { throw MessagingError.conversationNotFound }
    }

    /// Adds `message`, or replaces the one with its conversation, author and ID.
    func write(_ message: Message) throws {
        try database.run(
            """
            INSERT INTO messages (\(Rows.messageColumns)) VALUES (\(Rows.messagePlaceholders))
            ON CONFLICT(conversation_id, author, id) DO UPDATE SET \(Rows.messageUpdates)
            """,
            Rows.values(of: message)
        )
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
