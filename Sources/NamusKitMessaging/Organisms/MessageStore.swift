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
/// the same ID never replaces it. So a method names one message by its ``Message/Key``, which holds all three.
/// Only ``loadMessages(_:in:)`` takes bare IDs, as a reply names the message it quotes: of messages with one ID in the
/// conversation, which only a misbehaving sender causes, it gives this device's own, or else the one stored first.
///
/// History is ordered by each message's ``Message/historyDate``, which ``add(_:)`` files it by, and messages filed at
/// the same moment by the order they were added. Pages come oldest first. A ``Messenger`` adds what it sends and
/// receives; an app can also save and load messages directly, as to import history. A message removed from the store
/// stays out: a copy that arrives again later isn't added back, and nor is a message sent more than 30 days before
/// it's added, which the store couldn't tell from one it removed. Retention goes by each message's
/// ``Message/receivedDate``. For a data wipe, add the store's step with ``register(into:)``.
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
    /// A database an earlier version of this kit wrote moves on to this version's tables as it opens, a version at a
    /// time, each step in one transaction, and keeps what it holds.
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
            let version = try Schema.prepare(database, isFile: location != .inMemory)
            switch version {
            case 0: log.info("Opened a new history in \(public: place)")
            case Schema.version: log.info("Opened the history in \(public: place)")
            default: log.info("Opened the history in \(public: place), moved on from version \(version)")
            }
        } catch {
            log.error("Couldn't open the history in \(public: place): \(error)")
            throw error
        }
    }

    // MARK: Messages

    /// Adds a message, unless the store holds it already, or removed it: a copy that arrived twice, or after its
    /// message was removed, is dropped. So is a message sent more than 30 days ago: the store remembers removals that
    /// long, so it can't tell an older one from a copy of one it removed. To import older history, use
    /// ``save(_:)-(Message)``. An incoming message is dropped too when it arrives before a retention cutoff set later
    /// than now (see ``removeMessages(before:in:)``); an outgoing one is kept whatever the cutoff, as it doesn't
    /// arrive.
    ///
    /// The store files the message as it adds it, by its own clock, whatever dates the message holds: its
    /// ``Message/receivedDate`` is now, and its ``Message/historyDate`` is its sent date, or now if that's later, but
    /// never earlier than the latest message the conversation holds. So a message from someone whose clock runs
    /// behind still comes after those before it.
    ///
    /// - Returns: The message as added, with the dates it's filed by; nil when the store holds one with its
    ///   conversation, author and ID already, removed it, it's too old to tell, or it arrives before a cutoff.
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no conversation for it.
    @discardableResult
    public func add(_ message: Message) throws -> Message? {
        let id = message.id
        let conversationID = message.conversationID
        let added = try log.recordingFailure(to: "add message", id) { () throws -> Message? in
            try requireConversation(conversationID)
            let exclusion = try exclusion(
                of: id, in: .conversation(conversationID), by: message.author, sentNoLaterThan: message.sentDate
            )
            // A retention cutoff keeps out what arrives before it, not what this device sends.
            let isKeptOut = exclusion != nil && !(exclusion == .pastRetention && message.direction == .outgoing)
            guard !isKeptOut else {
                log.debug("Message \(redacted: id) was removed here, past retention or too old to tell: it stays out")
                return nil
            }
            guard let filed = try database.transaction({ try file(message) }) else {
                log.debug("Message \(redacted: id) is here already: the copy is dropped")
                return nil
            }
            return filed
        }
        guard let added else { return nil }
        log.debug("Added message \(redacted: id) to \(redacted: conversationID)")
        publish([.messagesSaved([added], in: conversationID)])
        return added
    }

    /// Saves a message as it is, dates and all: adds it, or replaces the one with its conversation, author and ID,
    /// which keeps its place among messages filed at the same moment.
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

    /// The message with `key`, or nil when the store holds none.
    public func loadMessage(_ key: Message.Key) throws -> Message? {
        let message = try log.recordingFailure(to: "load message", key.id) {
            try loadMessage(key.id, in: key.conversationID, by: key.author)
        }
        log.debug("Loaded message \(redacted: key.id): found \(message != nil)")
        return message
    }

    /// The messages with these IDs in one conversation, in history order, as for the messages its messages reply to:
    /// never one in another conversation. Of messages with one ID from different authors, it's this device's own, or
    /// else the one stored first.
    public func loadMessages(_ ids: some Sequence<Message.ID>, in conversationID: Conversation.ID) throws -> [Message] {
        let wanted = Set(ids)
        var found: [(sequence: Int64, message: Message)] = []
        try log.recordingFailure(to: "load messages of", conversationID) {
            for id in wanted {
                let rows = try database.query(
                    """
                    SELECT \(Rows.messageColumns), seq FROM messages WHERE conversation_id = ? AND id = ?
                    ORDER BY is_outgoing DESC, seq LIMIT 1
                    """,
                    [.text(conversationID.description), .text(id.rawValue)]
                ) { (sequence: $0.integer(Int32(Rows.messageColumnCount)), message: try Rows.message($0)) }
                found += rows
            }
        }
        log.debug("Loaded \(found.count) messages of \(redacted: conversationID) for \(wanted.count) identifiers")
        return found.sorted { lhs, rhs in
            lhs.message.historyDate != rhs.message.historyDate
                ? lhs.message.historyDate < rhs.message.historyDate
                : lhs.sequence < rhs.sequence
        }.map(\.message)
    }

    /// Removes the message with `key` from this device. Does nothing when the store holds none.
    ///
    /// The message stays out: a copy that arrives again isn't added back. The outbox is left alone, so a message sent
    /// from here that hasn't reached everyone still goes; ``Messenger/removeMessage(_:)`` takes it out too. To
    /// delete a message for everyone, use ``Messenger/delete(_:)``.
    public func removeMessage(_ key: Message.Key) throws {
        guard let message = try loadMessage(key) else {
            log.debug("Held no message \(redacted: key.id): nothing removed")
            return
        }
        try log.recordingFailure(to: "remove message", key.id) {
            try removeMessage(message)
        }
        log.info("Removed message \(redacted: key.id) from \(redacted: key.conversationID)")
    }

    // MARK: Internals

    func requireConversation(_ id: Conversation.ID) throws {
        let exists = try database.integer("SELECT 1 FROM conversations WHERE id = ?", [.text(id.description)])
        guard exists != nil else { throw MessagingError.conversationNotFound }
    }

    /// Files `message` after the latest message of its conversation, as ``add(_:)`` says, and inserts it, unless the
    /// store holds one with its conversation, author and ID. Run it in a transaction, so nothing comes between.
    ///
    /// - Returns: The message as filed, or nil for a copy of one the store holds.
    private func file(_ message: Message) throws -> Message? {
        let arrival = now().millisecondsSince1970
        let sent = min(message.sentDate.millisecondsSince1970, arrival)
        let latest = try database.integer(
            "SELECT history_ms FROM messages WHERE conversation_id = ? ORDER BY history_ms DESC LIMIT 1",
            [.text(message.conversationID.description)]
        )
        let history = max(sent, latest ?? sent)
        var filed = message
        filed.historyDate = Date(millisecondsSince1970: history)
        filed.receivedDate = Date(millisecondsSince1970: arrival)
        try database.run(
            """
            INSERT INTO messages (\(Rows.messageColumns)) VALUES (\(Rows.messagePlaceholders))
            ON CONFLICT(conversation_id, author, id) DO NOTHING
            """,
            Rows.values(of: filed)
        )
        guard database.changeCount > 0 else { return nil }
        if history > sent {
            log.debug("""
                Filed \(redacted: message.id) after its conversation's latest, \((history - sent) / 1_000)s behind its \
                sender's time
                """)
        }
        return filed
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

    /// Where the message with `key` is in its conversation's history.
    ///
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message, or it isn't in
    ///   `conversationID`.
    func position(
        of key: Message.Key,
        in conversationID: Conversation.ID
    ) throws -> (historyMilliseconds: Int64, sequence: Int64) {
        guard key.conversationID == conversationID else { throw MessagingError.messageNotFound }
        let rows = try database.query(
            "SELECT history_ms, seq FROM messages WHERE conversation_id = ? AND author = ? AND id = ?",
            [.text(conversationID.description), .blob(key.author.rawRepresentation), .text(key.id.rawValue)]
        ) { ($0.integer(0), $0.integer(1)) }
        guard let position = rows.first else { throw MessagingError.messageNotFound }
        return position
    }
}
