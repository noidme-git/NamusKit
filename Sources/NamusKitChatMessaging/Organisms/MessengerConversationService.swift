import NamusKitChatUI
import NamusKitMessaging

/// A conversation screen's service over NamusKitMessaging: history and changes from a `MessageStore`, and actions
/// through the `Messenger` that keeps it, in NamusKitChatUI's records.
///
/// Give it the messenger and the store the messenger was made with, so the changes the messenger's actions make reach
/// the screen, and the kind of part the messenger sends offers as, if the app names its own. Each call goes straight
/// to theirs, which write what they do to their own logs, under "messaging" and "messaging.store".
///
/// - **Records.** A conversation about a subject is a direct conversation with its person and that subject. A message
///   is named by its key: its conversation, its author's fingerprint as a `PersonID`, and its identifier. Its dates
///   are its own: the sent date for its bubble, the history date for its place.
/// - **Offers.** A part of the offer kind that holds a step reads as the record's offer, and an offer the screen sends
///   goes as that part, with the words standing for it. A part of any other kind stays as it is.
/// - **Refusals.** An identifier no NamusKitMessaging conversation or message can have throws
///   `MessagingError.conversationNotFound` or `messageNotFound`. A message the messenger won't change, such as a step
///   of an offer or one someone else sent, throws the screen's own `ConversationError.notAllowed(_:)`.
///
/// ```swift
/// let service = MessengerConversationService(messenger: messenger, store: store)
/// let model = ConversationModel(conversationID: ConversationRecord.ID(chat.id), service: service, people: people)
/// ```
public struct MessengerConversationService: ConversationService {
    /// The messenger that sends, edits, deletes, reacts and marks read.
    private let messenger: Messenger
    /// The store the messenger keeps its conversations in.
    private let store: MessageStore
    /// The kind of part the messenger sends offers as.
    private let offerKind: Message.Part.Kind

    /// Creates the service.
    ///
    /// - Parameters:
    ///   - messenger: The messenger that sends, edits, deletes, reacts and marks read.
    ///   - store: The store the messenger was made with.
    ///   - offerKind: The kind of part the messenger sends offers as: the one it was given, `Message.Offer.defaultKind`
    ///     by default.
    public init(messenger: Messenger, store: MessageStore, offerKind: Message.Part.Kind = Message.Offer.defaultKind) {
        self.messenger = messenger
        self.store = store
        self.offerKind = offerKind
    }

    /// The conversation with `id` in the store, or nil.
    ///
    /// - Throws: `MessagingError.conversationNotFound` for an identifier no NamusKitMessaging conversation has.
    public func loadConversation(_ id: ConversationRecord.ID) async throws -> ConversationRecord? {
        try await store.loadConversation(Self.conversation(id)).map(ConversationRecord.init)
    }

    /// A page of the conversation's history from the store, in history order.
    public func loadMessages(
        in conversationID: ConversationRecord.ID,
        before message: MessageRecord.Key?,
        limit: Int
    ) async throws -> [MessageRecord] {
        let before = try message.map(Self.message)
        return try await store.loadMessages(in: Self.conversation(conversationID), before: before, limit: limit)
            .map { MessageRecord($0, offerKind: offerKind) }
    }

    /// The conversation's messages with these identifiers in the store, whoever wrote them, in history order. An
    /// identifier no NamusKitMessaging message has finds nothing.
    public func loadMessages(
        _ ids: [MessageRecord.ID],
        in conversationID: ConversationRecord.ID
    ) async throws -> [MessageRecord] {
        let messageIDs = ids.compactMap { Message.ID(rawValue: $0.rawValue) }
        return try await store.loadMessages(messageIDs, in: Self.conversation(conversationID))
            .map { MessageRecord($0, offerKind: offerKind) }
    }

    /// How many messages from others in the conversation the store counts unread.
    public func unreadCount(in conversationID: ConversationRecord.ID) async throws -> Int {
        try await store.unreadCount(in: Self.conversation(conversationID))
    }

    /// The store's stream of the conversation's changes, as records. An identifier no NamusKitMessaging conversation
    /// has gets a stream that ends at once.
    public func updates(in conversationID: ConversationRecord.ID) async -> AsyncStream<ConversationRecord.Change> {
        guard let id = Conversation.ID(conversationID) else {
            return AsyncStream { $0.finish() }
        }
        let changes = await store.updates(in: id)
        let offerKind = offerKind
        let (stream, continuation) = AsyncStream.makeStream(of: ConversationRecord.Change.self)
        let task = Task {
            for await change in changes {
                if let record = ConversationRecord.Change(change, in: id, offerKind: offerKind) {
                    continuation.yield(record)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Sends a message through the messenger.
    ///
    /// - Throws: `MessagingError.messageNotFound` for a reply to an identifier no NamusKitMessaging message has, and
    ///   what the messenger throws, such as for a body it can't carry.
    @discardableResult
    public func send(
        _ body: MessageRecord.Body,
        in conversationID: ConversationRecord.ID,
        inReplyTo: MessageRecord.ID?
    ) async throws -> MessageRecord {
        let reply = try inReplyTo.map { id in
            guard let message = Message.ID(rawValue: id.rawValue) else { throw MessagingError.messageNotFound }
            return message
        }
        let sent = try await messenger.send(
            Message.Body(body, offerKind: offerKind),
            in: Self.conversation(conversationID),
            inReplyTo: reply
        )
        return MessageRecord(sent, offerKind: offerKind)
    }

    /// Sends a message again through the messenger.
    public func resend(_ message: MessageRecord.Key) async throws {
        try await refusing(.resend) { try await messenger.resend(Self.message(message)) }
    }

    /// Edits a message through the messenger. A step of an offer is never edited.
    @discardableResult
    public func edit(_ message: MessageRecord.Key, text: String) async throws -> MessageRecord {
        try await refusing(.edit) {
            MessageRecord(try await messenger.edit(Self.message(message), text: text), offerKind: offerKind)
        }
    }

    /// Deletes a message for everyone through the messenger.
    @discardableResult
    public func delete(_ message: MessageRecord.Key) async throws -> MessageRecord {
        try await refusing(.delete) {
            MessageRecord(try await messenger.delete(Self.message(message)), offerKind: offerKind)
        }
    }

    /// Removes a message from this device through the messenger, which takes it out of the outbox too.
    public func removeMessage(_ message: MessageRecord.Key) async throws {
        try await messenger.removeMessage(Self.message(message))
    }

    /// Reacts to a message, or takes the reaction back, through the messenger.
    @discardableResult
    public func react(to message: MessageRecord.Key, with emoji: String?) async throws -> MessageRecord {
        MessageRecord(try await messenger.react(to: Self.message(message), with: emoji), offerKind: offerKind)
    }

    /// Marks messages read through the messenger, which sends read receipts as its receipt policy allows.
    @discardableResult
    public func markRead(through message: MessageRecord.Key) async throws -> [MessageRecord] {
        try await messenger.markRead(through: Self.message(message)).map { MessageRecord($0, offerKind: offerKind) }
    }

    // MARK: Identifiers

    /// The NamusKitMessaging conversation `id` names.
    ///
    /// - Throws: `MessagingError.conversationNotFound` when no NamusKitMessaging conversation has it.
    static func conversation(_ id: ConversationRecord.ID) throws -> Conversation.ID {
        guard let conversation = Conversation.ID(id) else { throw MessagingError.conversationNotFound }
        return conversation
    }

    /// The NamusKitMessaging message `key` names.
    ///
    /// - Throws: `MessagingError.messageNotFound` when no NamusKitMessaging message has it.
    static func message(_ key: MessageRecord.Key) throws -> Message.Key {
        guard let message = Message.Key(key) else { throw MessagingError.messageNotFound }
        return message
    }

    /// Runs `work`, turning the messenger's refusal to change a message into the screen's own for `action`.
    private func refusing<Value>(_ action: MessageAction, _ work: () async throws -> Value) async throws -> Value {
        do {
            return try await work()
        } catch MessagingError.notEditable {
            throw ConversationError.notAllowed(action)
        }
    }
}
