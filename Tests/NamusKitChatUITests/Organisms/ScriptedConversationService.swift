import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitMessaging
import NamusKitSync
import NamusKitTesting

/// A conversation service that keeps one conversation's history in memory and behaves as NamusKitMessaging's does
/// where the model depends on it: pages oldest first, changes reported on the stream, read marks through a message.
/// A test can fail the next call of any operation, hold calls until it releases them, and read every call made.
actor ScriptedConversationService: ConversationService {
    /// A call the model made.
    enum Call: Hashable, Sendable {
        case loadConversation
        case loadPage(before: Message.ID?, limit: Int)
        case loadMessages(Set<Message.ID>)
        case unreadCount
        case send(text: String, attachmentCount: Int, inReplyTo: Message.ID?)
        case resend(Message.ID)
        case edit(Message.ID, text: String)
        case delete(Message.ID)
        case removeMessage(Message.ID)
        case react(Message.ID, emoji: String?)
        case markRead(through: Message.ID)
    }

    /// What a call does, for failing or holding it.
    enum Operation: Hashable, Sendable {
        case loadConversation, loadPage, loadMessages, unreadCount
        case send, resend, edit, delete, removeMessage, react, markRead
    }

    private(set) var conversation: Conversation?
    /// Every message in every conversation, in history order.
    private(set) var history: [Message]
    private(set) var calls: [Call] = []
    private var failures: [Operation: any Error] = [:]
    private var held: Set<Operation> = []
    private var waiting: [Operation: [CheckedContinuation<Void, Never>]] = [:]
    private var subscribers: [Int: AsyncStream<MessageStore.Change>.Continuation] = [:]
    private var subscriberCount = 0
    private let now: @Sendable () -> Date

    init(
        conversation: Conversation? = chat,
        messages: [Message] = [],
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

    /// How many calls of `operation` are held now.
    func heldCount(_ operation: Operation) -> Int {
        waiting[operation]?.count ?? 0
    }

    /// How many streams of changes are open: a stream closes once whoever follows it lets it go.
    var openStreamCount: Int {
        subscribers.count
    }

    /// Adds a message, or saves a change to one held, and reports it.
    func deliver(_ message: Message) {
        if let index = history.firstIndex(where: { $0.id == message.id && $0.author == message.author }) {
            history[index] = message
        } else {
            history.append(message)
            history.sort { $0.sentDate < $1.sentDate }
        }
        publish(.messagesSaved([message], in: message.conversationID))
    }

    /// Saves the conversation and reports it.
    func save(_ conversation: Conversation) {
        self.conversation = conversation
        publish(.conversationSaved(conversation))
    }

    /// Reports `change` as it is, without changing the history.
    func publish(_ change: MessageStore.Change) {
        for subscriber in subscribers.values {
            subscriber.yield(change)
        }
    }

    /// Forgets a stream that closed.
    private func close(_ subscriber: Int) {
        subscribers[subscriber] = nil
    }

    // MARK: ConversationService

    func loadConversation(_ id: Conversation.ID) async throws -> Conversation? {
        try await enter(.loadConversation, .loadConversation)
        return conversation?.id == id ? conversation : nil
    }

    func loadMessages(in conversationID: Conversation.ID, before message: Message.ID?, limit: Int) async throws
        -> [Message] {
        try await enter(.loadPage, .loadPage(before: message, limit: limit))
        var messages = history.filter { $0.conversationID == conversationID }
        if let message {
            guard let index = messages.firstIndex(where: { $0.id == message }) else {
                throw MessagingError.messageNotFound
            }
            messages = Array(messages[..<index])
        }
        return Array(messages.suffix(limit))
    }

    func loadMessages(_ ids: [Message.ID]) async throws -> [Message] {
        try await enter(.loadMessages, .loadMessages(Set(ids)))
        return history.filter { ids.contains($0.id) }
    }

    func unreadCount(in conversationID: Conversation.ID) async throws -> Int {
        try await enter(.unreadCount, .unreadCount)
        return history.count { message in
            message.conversationID == conversationID && message.direction == .incoming && !message.isRead
                && !message.isDeleted
        }
    }

    func updates(in conversationID: Conversation.ID) async -> AsyncStream<MessageStore.Change> {
        let (stream, continuation) = AsyncStream.makeStream(of: MessageStore.Change.self)
        subscriberCount += 1
        let subscriber = subscriberCount
        subscribers[subscriber] = continuation
        continuation.onTermination = { _ in
            Task { await self.close(subscriber) }
        }
        return stream
    }

    func send(_ body: Message.Body, in conversationID: Conversation.ID, inReplyTo: Message.ID?) async throws
        -> Message {
        try await enter(.send, .send(text: body.text, attachmentCount: body.attachments.count, inReplyTo: inReplyTo))
        guard let conversation, conversation.id == conversationID else { throw MessagingError.conversationNotFound }
        let message = Message(
            conversationID: conversationID,
            author: you.fingerprint,
            direction: .outgoing,
            sentDate: now(),
            body: body,
            inReplyTo: inReplyTo,
            deliveryStates: Dictionary(
                uniqueKeysWithValues: conversation.participants.map { ($0.fingerprint, DeliveryState.queued) }
            )
        )
        deliver(message)
        return message
    }

    func resend(_ id: Message.ID) async throws {
        try await enter(.resend, .resend(id))
        var message = try own(id)
        for (participant, state) in message.deliveryStates {
            if case .failed = state {
                message.deliveryStates[participant] = .queued
            }
        }
        deliver(message)
    }

    func edit(_ id: Message.ID, text: String) async throws -> Message {
        try await enter(.edit, .edit(id, text: text))
        var message = try own(id)
        message.body.text = text
        message.editDate = now()
        deliver(message)
        return message
    }

    func delete(_ id: Message.ID) async throws -> Message {
        try await enter(.delete, .delete(id))
        var message = try own(id)
        message.isDeleted = true
        message.body = Message.Body(text: "")
        message.reactions = []
        deliver(message)
        return message
    }

    func removeMessage(_ id: Message.ID) async throws {
        try await enter(.removeMessage, .removeMessage(id))
        guard let index = history.firstIndex(where: { $0.id == id }) else { return }
        let removed = history.remove(at: index)
        publish(.messagesRemoved([id], from: removed.conversationID))
    }

    func react(to id: Message.ID, with emoji: String?) async throws -> Message {
        try await enter(.react, .react(id, emoji: emoji))
        guard var message = history.first(where: { $0.id == id }) else { throw MessagingError.messageNotFound }
        guard !message.isDeleted else { throw MessagingError.notEditable }
        message.reactions.removeAll { $0.author == you.fingerprint }
        if let emoji {
            message.reactions.append(Reaction(author: you.fingerprint, emoji: emoji, date: now()))
        }
        deliver(message)
        return message
    }

    func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message] {
        try await enter(.markRead, .markRead(through: message))
        guard let last = history.firstIndex(where: { $0.id == message && $0.conversationID == conversationID }) else {
            throw MessagingError.messageNotFound
        }
        var read: [Message] = []
        for index in history.indices where index <= last {
            guard history[index].conversationID == conversationID,
                  history[index].direction == .incoming,
                  !history[index].isRead
            else { continue }
            history[index].isRead = true
            read.append(history[index])
        }
        if !read.isEmpty {
            publish(.messagesSaved(read, in: conversationID))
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

    /// The message with `id` the person sent and didn't delete.
    private func own(_ id: Message.ID) throws -> Message {
        guard let message = history.first(where: { $0.id == id }) else { throw MessagingError.messageNotFound }
        guard message.direction == .outgoing, !message.isDeleted else { throw MessagingError.notEditable }
        return message
    }
}

/// An error a test makes a call fail with.
struct ScriptedError: Error, Equatable {}
