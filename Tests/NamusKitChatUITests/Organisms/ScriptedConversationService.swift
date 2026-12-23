import Foundation
import NamusKitChatUI
import NamusKitCore

/// A conversation service that keeps one conversation's history in memory and behaves as a store would where the model
/// depends on it: pages oldest first, changes reported on the stream, read marks through a message. A test can fail
/// the next call of any operation, hold calls until it releases them, and read every call made.
actor ScriptedConversationService: ConversationService {
    /// A call the model made.
    enum Call: Hashable, Sendable {
        case loadConversation
        case loadPage(before: MessageRecord.Key?, limit: Int)
        case loadMessages(Set<MessageRecord.ID>)
        case unreadCount
        case send(
            text: String,
            attachmentCount: Int,
            inReplyTo: MessageRecord.ID?,
            part: MessageRecord.Part? = nil,
            offer: MessageRecord.Offer? = nil
        )
        case resend(MessageRecord.Key)
        case edit(MessageRecord.Key, text: String)
        case delete(MessageRecord.Key)
        case removeMessage(MessageRecord.Key)
        case react(MessageRecord.Key, emoji: String?)
        case markRead(through: MessageRecord.Key)
    }

    /// What a call does, for failing or holding it.
    enum Operation: Hashable, Sendable {
        case loadConversation, loadPage, loadMessages, unreadCount
        case send, resend, edit, delete, removeMessage, react, markRead
    }

    private(set) var conversation: ConversationRecord?
    /// Every message in every conversation, in history order.
    private(set) var history: [MessageRecord]
    private(set) var calls: [Call] = []
    private var failures: [Operation: any Error] = [:]
    private var held: Set<Operation> = []
    private var waiting: [Operation: [CheckedContinuation<Void, Never>]] = [:]
    private var subscribers: [Int: AsyncStream<ConversationRecord.Change>.Continuation] = [:]
    private var subscriberCount = 0
    private var holdsSendReports = false
    private var heldSendReports: [MessageRecord] = []
    private let now: @Sendable () -> Date

    init(
        conversation: ConversationRecord? = chat,
        messages: [MessageRecord] = [],
        now: @escaping @Sendable () -> Date = { at(1_000) }
    ) {
        self.conversation = conversation
        history = messages
        self.now = now
    }

    // MARK: Scripting

    /// Fails the next call of `operation` with `error`.
    func fail(_ operation: Operation, with error: any Error) {
        failures[operation] = error
    }

    /// Holds every call of `operation` until ``release(_:)``.
    func hold(_ operation: Operation) {
        held.insert(operation)
    }

    /// Lets held calls of `operation` go on, and those after them.
    func release(_ operation: Operation) {
        held.remove(operation)
        for continuation in waiting.removeValue(forKey: operation) ?? [] {
            continuation.resume()
        }
    }

    /// Keeps each message sent from now on without reporting it, until ``releaseSendReports()``: a store whose
    /// change comes after its send returns.
    func holdSendReports() {
        holdsSendReports = true
    }

    /// Reports the messages sent while their reports were held, and those sent after at once.
    func releaseSendReports() {
        holdsSendReports = false
        let held = heldSendReports
        heldSendReports = []
        for message in held {
            publish(.messagesSaved([message]))
        }
    }

    /// How many calls of `operation` are held now.
    func heldCount(_ operation: Operation) -> Int {
        waiting[operation]?.count ?? 0
    }

    /// How many streams of changes are open: a stream closes once whoever follows it lets it go.
    var openStreamCount: Int {
        subscribers.count
    }

    /// Adds a message, or saves a change to one held, and reports it.
    func deliver(_ message: MessageRecord) {
        if let index = history.firstIndex(where: { $0.key == message.key }) {
            history[index] = message
        } else {
            history.append(message)
            history.sort { $0.historyDate < $1.historyDate }
        }
        publish(.messagesSaved([message]))
    }

    /// Saves the conversation and reports it.
    func save(_ conversation: ConversationRecord) {
        self.conversation = conversation
        publish(.conversationSaved(conversation))
    }

    /// Reports `change` as it is, without changing the history.
    func publish(_ change: ConversationRecord.Change) {
        for subscriber in subscribers.values {
            subscriber.yield(change)
        }
    }

    /// Forgets a stream that closed.
    private func close(_ subscriber: Int) {
        subscribers[subscriber] = nil
    }

    // MARK: ConversationService

    func loadConversation(_ id: ConversationRecord.ID) async throws -> ConversationRecord? {
        try await enter(.loadConversation, .loadConversation)
        return conversation?.id == id ? conversation : nil
    }

    func loadMessages(in conversationID: ConversationRecord.ID, before message: MessageRecord.Key?, limit: Int)
        async throws -> [MessageRecord] {
        try await enter(.loadPage, .loadPage(before: message, limit: limit))
        var messages = history.filter { $0.key.conversationID == conversationID }
        if let message {
            guard let index = messages.firstIndex(where: { $0.key == message }) else {
                throw ScriptedServiceError.messageNotFound
            }
            messages = Array(messages[..<index])
        }
        return Array(messages.suffix(limit))
    }

    func loadMessages(_ ids: [MessageRecord.ID], in conversationID: ConversationRecord.ID) async throws
        -> [MessageRecord] {
        try await enter(.loadMessages, .loadMessages(Set(ids)))
        return history.filter { $0.key.conversationID == conversationID && ids.contains($0.key.id) }
    }

    func unreadCount(in conversationID: ConversationRecord.ID) async throws -> Int {
        try await enter(.unreadCount, .unreadCount)
        return history.count { message in
            message.key.conversationID == conversationID && message.direction == .incoming && !message.isRead
                && !message.isDeleted
        }
    }

    func updates(in conversationID: ConversationRecord.ID) async -> AsyncStream<ConversationRecord.Change> {
        let (stream, continuation) = AsyncStream.makeStream(of: ConversationRecord.Change.self)
        subscriberCount += 1
        let subscriber = subscriberCount
        subscribers[subscriber] = continuation
        continuation.onTermination = { _ in
            Task { await self.close(subscriber) }
        }
        return stream
    }

    func send(_ body: MessageRecord.Body, in conversationID: ConversationRecord.ID, inReplyTo: MessageRecord.ID?)
        async throws -> MessageRecord {
        let call = Call.send(
            text: body.text,
            attachmentCount: body.attachments.count,
            inReplyTo: inReplyTo,
            part: body.part,
            offer: body.offer
        )
        try await enter(.send, call)
        guard let conversation, conversation.id == conversationID else {
            throw ScriptedServiceError.conversationNotFound
        }
        let message = MessageRecord(
            key: MessageRecord.Key(conversationID: conversationID, author: you.id, id: MessageRecord.ID()),
            direction: .outgoing,
            sentDate: now(),
            body: body,
            inReplyTo: inReplyTo,
            status: .pending
        )
        if holdsSendReports {
            history.append(message)
            heldSendReports.append(message)
        } else {
            deliver(message)
        }
        return message
    }

    func resend(_ message: MessageRecord.Key) async throws {
        try await enter(.resend, .resend(message))
        var message = try own(message)
        if message.status == .failed {
            message.status = .pending
        }
        deliver(message)
    }

    func edit(_ message: MessageRecord.Key, text: String) async throws -> MessageRecord {
        try await enter(.edit, .edit(message, text: text))
        var message = try own(message)
        message.body.text = text
        message.isEdited = true
        deliver(message)
        return message
    }

    func delete(_ message: MessageRecord.Key) async throws -> MessageRecord {
        try await enter(.delete, .delete(message))
        var message = try own(message)
        message.isDeleted = true
        message.body = MessageRecord.Body(text: "")
        message.reactions = []
        deliver(message)
        return message
    }

    func removeMessage(_ message: MessageRecord.Key) async throws {
        try await enter(.removeMessage, .removeMessage(message))
        guard let index = history.firstIndex(where: { $0.key == message }) else { return }
        history.remove(at: index)
        publish(.messagesRemoved([message]))
    }

    func react(to message: MessageRecord.Key, with emoji: String?) async throws -> MessageRecord {
        try await enter(.react, .react(message, emoji: emoji))
        guard var message = history.first(where: { $0.key == message }) else {
            throw ScriptedServiceError.messageNotFound
        }
        guard !message.isDeleted else { throw ScriptedServiceError.notEditable }
        message.reactions.removeAll { $0.author == you.id }
        if let emoji {
            message.reactions.append(MessageRecord.Reaction(author: you.id, emoji: emoji, date: now()))
        }
        deliver(message)
        return message
    }

    func markRead(through message: MessageRecord.Key) async throws -> [MessageRecord] {
        try await enter(.markRead, .markRead(through: message))
        guard let last = history.firstIndex(where: { $0.key == message }) else {
            throw ScriptedServiceError.messageNotFound
        }
        var read: [MessageRecord] = []
        for index in history.indices where index <= last {
            guard history[index].key.conversationID == message.conversationID,
                  history[index].direction == .incoming,
                  !history[index].isRead
            else { continue }
            history[index].isRead = true
            read.append(history[index])
        }
        if !read.isEmpty {
            publish(.messagesSaved(read))
        }
        return read
    }

    // MARK: Helpers

    /// Records a call, holds it while its operation is held, and throws the failure set for it.
    private func enter(_ operation: Operation, _ call: Call) async throws {
        calls.append(call)
        if held.contains(operation) {
            await withCheckedContinuation { waiting[operation, default: []].append($0) }
        }
        if let error = failures.removeValue(forKey: operation) {
            throw error
        }
    }

    /// The message with `key` the person sent and didn't delete.
    private func own(_ key: MessageRecord.Key) throws -> MessageRecord {
        guard let message = history.first(where: { $0.key == key }) else {
            throw ScriptedServiceError.messageNotFound
        }
        guard message.direction == .outgoing, !message.isDeleted else { throw ScriptedServiceError.notEditable }
        return message
    }
}

/// An error a test makes a call fail with.
struct ScriptedError: Error, Equatable {}

/// What the scripted service throws when a call names something it doesn't hold, or can't change, as a store would.
enum ScriptedServiceError: Error, Equatable {
    /// No such conversation.
    case conversationNotFound
    /// No such message.
    case messageNotFound
    /// The message isn't the person's own, or is deleted.
    case notEditable
}
