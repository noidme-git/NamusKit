import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync

/// Keeps conversations and their messages on the device: history by date, unread counts, receipts, retention, and
/// streams of changes for screens and for a search index.
///
/// The store is an SQLite database, through the system's SQLite. A history grows to many thousands of messages, and
/// what a chat app asks of it most, a page of a conversation by date, an unread count, one message's ticks, every
/// message older than a date, is what an indexed table answers without reading the rest; a store of whole files
/// would read and rewrite a conversation's file for each message that arrives. Deleted rows are overwritten on disk,
/// so a deleted message doesn't linger in free pages.
///
/// ```swift
/// let store = try MessageStore(location: .file(.applicationSupportDirectory.appending(path: "messages.sqlite")))
/// let page = try await store.loadMessages(in: conversation.id, limit: 50)
/// for await summaries in await store.summaryUpdates() {
///     inbox.show(summaries)
/// }
/// ```
///
/// History is ordered by each message's ``Message/sentDate``, and messages sent at the same moment by the order they
/// were added. Pages come oldest first. A ``Messenger`` adds what it sends and receives; an app can also save and
/// load messages directly, as to import history. For a data wipe, add the store's step with ``register(into:)``.
public actor MessageStore {
    /// Where a store keeps its database.
    public enum Location: Sendable, Hashable {
        /// In the SQLite file at this URL, created if needed, with the files SQLite keeps beside it.
        ///
        /// The files take the data protection of the directory they're made in. Messages are personal: on iOS, keep
        /// them at least until the first unlock, and out of backups if the app's privacy promises call for it.
        case file(URL)
        /// In memory, gone when the store is released: for tests and previews.
        case inMemory
    }

    /// A change to what the store holds, for screens that follow it and for a search index that feeds from it.
    public enum Change: Sendable, Hashable {
        /// A conversation was added, or changed, such as its title, members or flags.
        case conversationSaved(Conversation)
        /// A conversation was removed, after its messages (reported first by ``messagesRemoved(_:from:)``).
        case conversationRemoved(Conversation.ID)
        /// Messages of one conversation were added, or changed: edited, deleted for everyone, reacted to, read, or
        /// moved on by a receipt. Each carries all it holds now; one deleted for everyone has an empty body.
        case messagesSaved([Message], in: Conversation.ID)
        /// Messages of one conversation were removed from the store, as by retention or by the person.
        case messagesRemoved([Message.ID], from: Conversation.ID)
        /// Everything was removed, as by a data wipe.
        case allRemoved

        /// The conversation the change is in; nil for ``allRemoved``.
        public var conversationID: Conversation.ID? {
            switch self {
            case .conversationSaved(let conversation): conversation.id
            case .conversationRemoved(let id): id
            case .messagesSaved(_, let id): id
            case .messagesRemoved(_, let id): id
            case .allRemoved: nil
            }
        }
    }

    let database: Database
    private let log: Log
    /// A name for the store's step in a data wipe.
    private let wipeID: String

    private var lastSubscriberID = 0
    private var changeSubscribers: [Int: (conversationID: Conversation.ID?, continuation: AsyncStream<Change>.Continuation)] = [:]
    private var summarySubscribers: [Int: (includingArchived: Bool, continuation: AsyncStream<[ConversationSummary]>.Continuation)] = [:]

    /// Opens a store, creating its database if needed.
    ///
    /// - Parameters:
    ///   - location: Where the database is: a file, or memory.
    ///   - log: Where the store writes what goes wrong, under its own category, with identifiers redacted.
    /// - Throws: ``MessagingError/storageFailed(code:)`` when the database can't be opened or set up, and
    ///   ``MessagingError/unsupportedVersion`` when a newer version of this kit wrote it.
    public init(location: Location, log: Log = .disabled) throws {
        var log = log
        log.category = "messages"
        self.log = log
        switch location {
        case .file(let url):
            database = try Database(path: url.path(percentEncoded: false))
            wipeID = "messages:\(url.lastPathComponent)"
        case .inMemory:
            database = try Database(path: ":memory:")
            wipeID = "messages:memory"
        }
        try Schema.prepare(database, isFile: location != .inMemory)
    }

    deinit {
        for subscriber in changeSubscribers.values {
            subscriber.continuation.finish()
        }
        for subscriber in summarySubscribers.values {
            subscriber.continuation.finish()
        }
    }

    // MARK: Conversations

    /// Adds a conversation, or saves changes to one the store holds, such as its title, participants or flags.
    ///
    /// - Throws: ``MessagingError/invalidConversation`` for a conversation that isn't well formed: one with a person
    ///   must hold exactly that person, and a group's needs a valid identifier and no participant twice.
    public func save(_ conversation: Conversation) throws {
        guard conversation.isValid else { throw MessagingError.invalidConversation }
        try database.run(
            """
            INSERT INTO conversations (id, participants, title, is_muted, is_archived) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET participants = excluded.participants, title = excluded.title,
                is_muted = excluded.is_muted, is_archived = excluded.is_archived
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
        let rows = try database.query(
            """
            SELECT \(Rows.conversationColumns),
                (SELECT count(*) FROM messages m WHERE m.conversation_id = c.id
                    AND m.is_outgoing = 0 AND m.is_read = 0 AND m.is_deleted = 0),
                (SELECT m.seq FROM messages m WHERE m.conversation_id = c.id ORDER BY m.sent_ms DESC, m.seq DESC LIMIT 1)
            FROM conversations c
            WHERE ? OR c.is_archived = 0
            ORDER BY c.rowid DESC
            """,
            [.integer(includingArchived ? 1 : 0)]
        ) { cursor in
            (
                conversation: try Rows.conversation(cursor),
                unreadCount: Int(cursor.integer(5)),
                lastSequence: cursor.isNull(6) ? nil : cursor.integer(6)
            )
        }
        var summaries: [ConversationSummary] = []
        summaries.reserveCapacity(rows.count)
        for row in rows {
            let lastMessage = try row.lastSequence.flatMap { try loadMessage(sequence: $0) }
            summaries.append(ConversationSummary(
                conversation: row.conversation,
                lastMessage: lastMessage,
                unreadCount: row.unreadCount
            ))
        }
        // Stable, so conversations without messages keep their newest-first order.
        return summaries.enumerated().sorted { lhs, rhs in
            switch (lhs.element.lastMessage?.sentDate, rhs.element.lastMessage?.sentDate) {
            case let (left?, right?) where left != right: left > right
            case (.some, nil): true
            case (nil, .some): false
            default: lhs.offset < rhs.offset
            }
        }.map(\.element)
    }

    /// Removes a conversation and every message in it. Does nothing when the store holds none with `id`.
    public func removeConversation(_ id: Conversation.ID) throws {
        let removed = try database.transaction {
            let ids = try database.query(
                "SELECT id FROM messages WHERE conversation_id = ? ORDER BY sent_ms, seq",
                [.text(id.description)]
            ) { Message.ID(validating: $0.text(0) ?? "") }.compactMap { $0 }
            try database.run("DELETE FROM messages WHERE conversation_id = ?", [.text(id.description)])
            try database.run("DELETE FROM conversations WHERE id = ?", [.text(id.description)])
            return (ids, database.changeCount > 0)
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

    /// Adds a message, unless the store holds one with its ID already: a copy that arrived twice is dropped.
    ///
    /// - Returns: Whether the message was added: false when one with its ID was there.
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no conversation for it.
    @discardableResult
    public func add(_ message: Message) throws -> Bool {
        try requireConversation(message.conversationID)
        try database.run(
            "INSERT INTO messages (\(Rows.messageColumns)) VALUES (\(Rows.messagePlaceholders)) ON CONFLICT(id) DO NOTHING",
            Rows.values(of: message)
        )
        guard database.changeCount > 0 else { return false }
        publish([.messagesSaved([message], in: message.conversationID)])
        return true
    }

    /// Saves a message: adds it, or replaces the one with its ID, which keeps its place among messages sent at the
    /// same moment.
    ///
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no conversation for it.
    public func save(_ message: Message) throws {
        try requireConversation(message.conversationID)
        try write(message)
        publish([.messagesSaved([message], in: message.conversationID)])
    }

    /// The message with `id`, or nil when the store holds none.
    public func loadMessage(_ id: Message.ID) throws -> Message? {
        try database.query(
            "SELECT \(Rows.messageColumns) FROM messages WHERE id = ?",
            [.text(id.rawValue)],
            Rows.message
        ).first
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

    /// A page of a conversation's history, oldest first: the latest messages, or those just before one already
    /// shown.
    ///
    /// ```swift
    /// var page = try await store.loadMessages(in: id, limit: 50)
    /// // Scrolled to the top:
    /// page = try await store.loadMessages(in: id, before: page.first?.id, limit: 50) + page
    /// ```
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The message the page ends just before, or nil, the default, for the latest messages.
    ///   - limit: The most messages to return.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    public func loadMessages(in conversationID: Conversation.ID, before message: Message.ID? = nil, limit: Int) throws -> [Message] {
        guard limit > 0 else { return [] }
        guard let message else {
            return try database.query(
                "SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ? ORDER BY sent_ms DESC, seq DESC LIMIT ?",
                [.text(conversationID.description), .integer(Int64(limit))],
                Rows.message
            ).reversed()
        }
        let position = try position(of: message, in: conversationID)
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                AND (sent_ms < ? OR (sent_ms = ? AND seq < ?))
            ORDER BY sent_ms DESC, seq DESC LIMIT ?
            """,
            [
                .text(conversationID.description), .integer(position.sentMilliseconds),
                .integer(position.sentMilliseconds), .integer(position.sequence), .integer(Int64(limit)),
            ],
            Rows.message
        ).reversed()
    }

    /// A page of a conversation's history, oldest first: the messages just after one already shown.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The message the page starts just after.
    ///   - limit: The most messages to return.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    public func loadMessages(in conversationID: Conversation.ID, after message: Message.ID, limit: Int) throws -> [Message] {
        guard limit > 0 else { return [] }
        let position = try position(of: message, in: conversationID)
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ?
                AND (sent_ms > ? OR (sent_ms = ? AND seq > ?))
            ORDER BY sent_ms, seq LIMIT ?
            """,
            [
                .text(conversationID.description), .integer(position.sentMilliseconds),
                .integer(position.sentMilliseconds), .integer(position.sequence), .integer(Int64(limit)),
            ],
            Rows.message
        )
    }

    /// A page of a conversation's history, oldest first, from the first message sent at or after `date`: to jump to
    /// a day, or, from the distant past, to read a whole conversation page by page.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - date: The earliest sent date to return.
    ///   - limit: The most messages to return.
    public func loadMessages(in conversationID: Conversation.ID, sentSince date: Date, limit: Int) throws -> [Message] {
        guard limit > 0 else { return [] }
        return try database.query(
            "SELECT \(Rows.messageColumns) FROM messages WHERE conversation_id = ? AND sent_ms >= ? ORDER BY sent_ms, seq LIMIT ?",
            [.text(conversationID.description), .integer(date.millisecondsSince1970), .integer(Int64(limit))],
            Rows.message
        )
    }

    /// Removes a message from this device. Does nothing when the store holds none with `id`.
    ///
    /// To delete a message for everyone, use ``Messenger/delete(_:)``.
    public func removeMessage(_ id: Message.ID) throws {
        guard let message = try loadMessage(id) else { return }
        try database.run("DELETE FROM messages WHERE id = ?", [.text(id.rawValue)])
        publish([.messagesRemoved([id], from: message.conversationID)])
    }

    // MARK: Unread

    /// How many incoming messages haven't been read, not counting deleted ones: in one conversation, or in all of
    /// them.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation, or nil, the default, for every conversation.
    ///   - includingMuted: Whether to count muted conversations when counting all of them, as an app badge may not;
    ///     true by default.
    public func unreadCount(in conversationID: Conversation.ID? = nil, includingMuted: Bool = true) throws -> Int {
        let count: Int64? = if let conversationID {
            try database.integer(
                "SELECT count(*) FROM messages WHERE conversation_id = ? AND is_outgoing = 0 AND is_read = 0 AND is_deleted = 0",
                [.text(conversationID.description)]
            )
        } else {
            try database.integer(
                """
                SELECT count(*) FROM messages m JOIN conversations c ON c.id = m.conversation_id
                WHERE m.is_outgoing = 0 AND m.is_read = 0 AND m.is_deleted = 0 AND (? OR c.is_muted = 0)
                """,
                [.integer(includingMuted ? 1 : 0)]
            )
        }
        return Int(count ?? 0)
    }

    /// Marks every incoming message in a conversation as read, up to and including `message` in history order.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation.
    ///   - message: The last message read, such as the latest one on screen.
    /// - Returns: The messages this marked read, oldest first: those that weren't already, for read receipts.
    /// - Throws: ``MessagingError/messageNotFound`` when `message` isn't in the conversation.
    @discardableResult
    public func markRead(in conversationID: Conversation.ID, through message: Message.ID) throws -> [Message] {
        let position = try position(of: message, in: conversationID)
        let unreadCondition = """
            conversation_id = ? AND is_outgoing = 0 AND is_read = 0
                AND (sent_ms < ? OR (sent_ms = ? AND seq <= ?))
            """
        let values: [Database.Value] = [
            .text(conversationID.description), .integer(position.sentMilliseconds),
            .integer(position.sentMilliseconds), .integer(position.sequence),
        ]
        let marked = try database.transaction {
            let unread = try database.query(
                "SELECT \(Rows.messageColumns) FROM messages WHERE \(unreadCondition) ORDER BY sent_ms, seq",
                values,
                Rows.message
            )
            try database.run("UPDATE messages SET is_read = 1 WHERE \(unreadCondition)", values)
            return unread.map { message in
                var read = message
                read.isRead = true
                return read
            }
        }
        if !marked.isEmpty {
            publish([.messagesSaved(marked, in: conversationID)])
        }
        return marked
    }

    // MARK: Retention

    /// Removes every message sent before `date`, in one conversation or in all of them, as for a setting that keeps
    /// messages for some days.
    ///
    /// ```swift
    /// let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: .now)!
    /// try await store.removeMessages(sentBefore: cutoff)
    /// ```
    ///
    /// - Parameters:
    ///   - date: Messages sent before it are removed.
    ///   - conversationID: The conversation, or nil, the default, for every conversation.
    /// - Returns: How many messages were removed.
    @discardableResult
    public func removeMessages(sentBefore date: Date, in conversationID: Conversation.ID? = nil) throws -> Int {
        let cutoff = date.millisecondsSince1970
        let filter = conversationID.map { Database.Value.text($0.description) } ?? .null
        let removed = try database.transaction {
            let rows = try database.query(
                "SELECT id, conversation_id FROM messages WHERE sent_ms < ? AND (?2 IS NULL OR conversation_id = ?2) ORDER BY sent_ms, seq",
                [.integer(cutoff), filter]
            ) { cursor in (cursor.text(0) ?? "", cursor.text(1) ?? "") }
            try database.run(
                "DELETE FROM messages WHERE sent_ms < ? AND (?2 IS NULL OR conversation_id = ?2)",
                [.integer(cutoff), filter]
            )
            return rows
        }
        var byConversation: [Conversation.ID: [Message.ID]] = [:]
        var order: [Conversation.ID] = []
        for (id, conversation) in removed {
            guard let messageID = Message.ID(validating: id), let conversationID = Conversation.ID(conversation) else {
                continue
            }
            if byConversation[conversationID] == nil {
                order.append(conversationID)
            }
            byConversation[conversationID, default: []].append(messageID)
        }
        publish(order.map { .messagesRemoved(byConversation[$0] ?? [], from: $0) })
        if !removed.isEmpty {
            log.info("Removed \(removed.count) messages by retention")
        }
        return removed.count
    }

    /// Removes every conversation and message, as for a data wipe.
    public func removeAll() throws {
        try database.transaction {
            try database.run("DELETE FROM messages")
            try database.run("DELETE FROM conversations")
        }
        // Gives the freed pages back, so nothing deleted lingers in the file.
        try database.execute("VACUUM")
        publish([.allRemoved])
        log.notice("Removed every message")
    }

    /// Adds the store's step to a data wipe, in its ``DataWipe/Phase/erase`` phase.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step(wipeID) { try await self.removeAll() })
    }

    // MARK: Streams

    /// A stream of every change from now on, in the order they happen: for a search index to feed from, or anything
    /// else that mirrors the store.
    ///
    /// An index that starts late reads what's there first: each conversation from ``loadSummaries(includingArchived:)``,
    /// page by page with ``loadMessages(in:sentSince:limit:)``. A stream ends when the task iterating it is cancelled,
    /// or when the store is released.
    public func updates() -> AsyncStream<Change> {
        subscribe(to: nil)
    }

    /// A stream of the changes to one conversation from now on: its messages saved and removed, the conversation
    /// saved, and its removal. ``Change/allRemoved`` comes too.
    public func updates(in conversationID: Conversation.ID) -> AsyncStream<Change> {
        subscribe(to: conversationID)
    }

    /// A stream of the list of conversations, as ``loadSummaries(includingArchived:)`` returns it: now, and again
    /// after every change.
    ///
    /// - Parameter includingArchived: Whether to list archived conversations too; true by default.
    public func summaryUpdates(includingArchived: Bool = true) -> AsyncStream<[ConversationSummary]> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: [ConversationSummary].self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let id = nextSubscriberID()
        summarySubscribers[id] = (includingArchived, continuation)
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        do {
            continuation.yield(try loadSummaries(includingArchived: includingArchived))
        } catch {
            log.error("Couldn't list conversations: \(error)")
        }
        return stream
    }

    // MARK: For the messenger

    /// Changes the message with `id` with `change`, which says whether it changed anything, and saves it if so.
    ///
    /// - Returns: The message as saved, or nil when the store holds none with `id` or nothing changed.
    @discardableResult
    func update(_ id: Message.ID, _ change: @Sendable (inout Message) throws -> Bool) throws -> Message? {
        guard var message = try loadMessage(id), try change(&message) else { return nil }
        try write(message)
        publish([.messagesSaved([message], in: message.conversationID)])
        return message
    }

    /// The outgoing messages that haven't reached every participant, oldest first.
    func loadUndeliveredMessages(in conversationID: Conversation.ID? = nil) throws -> [Message] {
        let filter = conversationID.map { Database.Value.text($0.description) } ?? .null
        return try database.query(
            """
            SELECT \(Rows.messageColumns) FROM messages
            WHERE is_outgoing = 1 AND overall_state < ? AND (?2 IS NULL OR conversation_id = ?2)
            ORDER BY sent_ms, seq
            """,
            [.integer(Int64(DeliveryState.delivered.storageCode)), filter],
            Rows.message
        )
    }

    // MARK: Internals

    private func requireConversation(_ id: Conversation.ID) throws {
        let exists = try database.integer("SELECT 1 FROM conversations WHERE id = ?", [.text(id.description)])
        guard exists != nil else { throw MessagingError.conversationNotFound }
    }

    private func write(_ message: Message) throws {
        try database.run(
            """
            INSERT INTO messages (\(Rows.messageColumns)) VALUES (\(Rows.messagePlaceholders))
            ON CONFLICT(id) DO UPDATE SET \(Rows.messageUpdates)
            """,
            Rows.values(of: message)
        )
    }

    private func loadMessage(sequence: Int64) throws -> Message? {
        try database.query(
            "SELECT \(Rows.messageColumns) FROM messages WHERE seq = ?",
            [.integer(sequence)],
            Rows.message
        ).first
    }

    /// Where `message` is in its conversation's history.
    private func position(
        of message: Message.ID,
        in conversationID: Conversation.ID
    ) throws -> (sentMilliseconds: Int64, sequence: Int64) {
        let rows = try database.query(
            "SELECT sent_ms, seq FROM messages WHERE id = ? AND conversation_id = ?",
            [.text(message.rawValue), .text(conversationID.description)]
        ) { ($0.integer(0), $0.integer(1)) }
        guard let position = rows.first else { throw MessagingError.messageNotFound }
        return position
    }

    private func nextSubscriberID() -> Int {
        lastSubscriberID &+= 1
        return lastSubscriberID
    }

    private func subscribe(to conversationID: Conversation.ID?) -> AsyncStream<Change> {
        let (stream, continuation) = AsyncStream.makeStream(of: Change.self)
        let id = nextSubscriberID()
        changeSubscribers[id] = (conversationID, continuation)
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        return stream
    }

    private func unsubscribe(_ id: Int) {
        changeSubscribers[id] = nil
        summarySubscribers[id] = nil
    }

    /// Tells the subscribers about `changes`.
    private func publish(_ changes: [Change]) {
        guard !changes.isEmpty else { return }
        for subscriber in changeSubscribers.values {
            for change in changes {
                guard let wanted = subscriber.conversationID else {
                    subscriber.continuation.yield(change)
                    continue
                }
                if change.conversationID == nil || change.conversationID == wanted {
                    subscriber.continuation.yield(change)
                }
            }
        }
        guard !summarySubscribers.isEmpty else { return }
        var lists: [Bool: [ConversationSummary]] = [:]
        for subscriber in summarySubscribers.values {
            do {
                let list = try lists[subscriber.includingArchived]
                    ?? loadSummaries(includingArchived: subscriber.includingArchived)
                lists[subscriber.includingArchived] = list
                subscriber.continuation.yield(list)
            } catch {
                log.error("Couldn't list conversations: \(error)")
            }
        }
    }
}
