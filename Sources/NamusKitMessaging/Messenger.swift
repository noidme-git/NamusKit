import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync

/// Sends and receives the messages of a person's conversations: seals what goes out to each participant and hands it
/// to an outbox, opens what comes in, keeps both in a ``MessageStore``, and follows receipts to the ticks each message
/// shows.
///
/// - **One conversation per person.** Everything to or from a person lands in the conversation keyed by their
///   fingerprint, whichever transport carried it. A message from someone new starts that conversation.
/// - **Going out.** Each message, edit, deletion or reaction is sealed to each participant with NamusKitIdentity and
///   added to the ``NamusKitSync/Outbox`` as one item per participant. An item's destination is the participant's
///   fingerprint in hexadecimal, so the app's transports look up where to carry it by that. The outbox's states drive
///   each participant's ``Message/deliveryStates``.
/// - **Coming in.** ``receive(_:)`` opens sealed data, which proves who sent it, decodes it, and drops copies that
///   arrive twice by their IDs. It answers what arrived with a delivery receipt, and ``markRead(in:through:)`` sends
///   read receipts as the ``ReceiptPolicy`` allows.
/// - **Receipts.** Receipts count only from the participants a message went to, and are merged with the outbox's
///   updates so that repeated, late and out-of-order ones never take a message back.
///
/// ```swift
/// let messenger = Messenger(identity: identity, store: store, outbox: outbox, log: log)
/// await messenger.start()
/// try await outbox.start()
///
/// let chat = try await messenger.conversation(with: contact)
/// try await messenger.send(Message.Body(text: "On my way"), in: chat.id)
///
/// // Wherever a transport delivers data for this device:
/// let received = try await messenger.receive(sealedData)
/// ```
///
/// Call ``start()`` before starting the outbox, so no update is missed.
public actor Messenger {
    /// What ``receive(_:)`` did with what arrived.
    public enum Received: Sendable, Hashable {
        /// A new message, now in the store.
        case message(Message)
        /// An edit, a deletion or a reaction changed this message.
        case change(Message)
        /// A change to a message that hasn't arrived yet, kept to apply when it does.
        case pending
        /// Receipts moved these messages on; empty when none of them changed what a message shows.
        case receipts([Message])
        /// A copy of something received already, or a change that's older than what the message shows.
        case duplicate
        /// Something a newer version of this kit sends, which this one skips.
        case unknown
    }

    let identity: Identity
    let store: MessageStore
    let outbox: Outbox
    let now: @Sendable () -> Date
    let log: Log

    /// Which receipts are sent, and how others' read receipts count.
    public private(set) var receiptPolicy: ReceiptPolicy

    /// The receipts in the outbox, which leave it once a transport accepts them.
    var receiptItems: Set<ItemKey> = []
    /// The events received lately that aren't messages, by sender, to drop copies.
    var receivedEvents = DuplicateFilter<EventKey>(capacity: 10_000)
    /// Changes to messages that haven't arrived yet, by the message they change.
    var pendingChanges: [Message.ID: [(event: Event, sender: PublicIdentity)]] = [:]
    /// The messages of ``pendingChanges``, oldest first, to forget the oldest when there are too many.
    var pendingOrder: [Message.ID] = []
    /// The task that follows the outbox's updates.
    private var followTask: Task<Void, Never>?

    /// How long a receipt waits for a transport before it's given up on.
    static let receiptLifetime: TimeInterval = 3 * 86_400
    /// The most messages changes wait for.
    static let maximumPendingMessages = 500

    /// Creates a messenger. It follows the outbox from ``start()``.
    ///
    /// - Parameters:
    ///   - identity: This device's identity: it seals what goes out and opens what comes in.
    ///   - store: Where conversations and messages are kept.
    ///   - outbox: Where what goes out waits until it gets there. Give the messenger an outbox of its own, or one
    ///     whose other items don't use the participants' fingerprints as destinations.
    ///   - receiptPolicy: Which receipts are sent; read receipts on by default.
    ///   - now: The clock messages and receipts are dated by.
    ///   - log: Where the messenger writes what happens, under its own category, with identifiers redacted.
    public init(
        identity: Identity,
        store: MessageStore,
        outbox: Outbox,
        receiptPolicy: ReceiptPolicy = ReceiptPolicy(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.identity = identity
        self.store = store
        self.outbox = outbox
        self.receiptPolicy = receiptPolicy
        self.now = now
        var log = log
        log.category = "messenger"
        self.log = log
    }

    deinit {
        followTask?.cancel()
    }

    // MARK: Running

    /// Starts following the outbox, so each participant's delivery state follows it, and hands the outbox again any
    /// message the last run stored but didn't get to add to it. Calling it again does nothing.
    public func start() async {
        guard followTask == nil else { return }
        let updates = await outbox.updates()
        followTask = Task { [weak self] in
            for await update in updates {
                guard let self else { return }
                await self.apply(update)
            }
        }
        await resumeQueuedMessages()
    }

    /// Stops following the outbox. The outbox goes on sending; states it reports meanwhile aren't recorded.
    public func stop() {
        followTask?.cancel()
        followTask = nil
    }

    /// Changes which receipts are sent from now on, as when the person changes the setting. Messages read before
    /// aren't reported afterwards.
    public func setReceiptPolicy(_ policy: ReceiptPolicy) {
        receiptPolicy = policy
    }

    // MARK: Conversations

    /// The conversation with `person`, added to the store if it isn't there yet.
    public func conversation(with person: PublicIdentity) async throws -> Conversation {
        if let existing = try await store.loadConversation(.direct(person.fingerprint)) {
            return existing
        }
        let conversation = Conversation(with: person)
        try await store.save(conversation)
        return conversation
    }

    /// Removes a conversation and its messages from this device, and takes what waits to be sent in it out of the
    /// outbox. Others keep their copies.
    public func removeConversation(_ id: Conversation.ID) async throws {
        switch id {
        case .direct(let person):
            await outbox.cancelAll(to: person.destination)
        case .group:
            for message in try await store.loadUndeliveredMessages(in: id) {
                for participant in message.deliveryStates.keys {
                    await outbox.cancel(message.id.rawValue, to: participant.destination)
                }
            }
        }
        try await store.removeConversation(id)
    }

    // MARK: Sending

    /// Sends a message to everyone in a conversation.
    ///
    /// The message is stored at once, queued for each participant, and moves on as the outbox and the receipts say.
    ///
    /// - Parameters:
    ///   - body: What the message says.
    ///   - conversationID: The conversation.
    ///   - replyTo: The message this one replies to, if any.
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/emptyMessage`` for a body with nothing to show, ``MessagingError/tooLarge`` for
    ///   one too large to send, and ``MessagingError/conversationNotFound`` when the store holds no such conversation.
    @discardableResult
    public func send(_ body: Message.Body, in conversationID: Conversation.ID, replyingTo replyTo: Message.ID? = nil) async throws -> Message {
        guard !body.isEmpty else { throw MessagingError.emptyMessage }
        let conversation = try await requireConversation(conversationID)
        let message = Message(
            conversationID: conversationID,
            author: identity.fingerprint,
            direction: .outgoing,
            sentDate: now(),
            body: body,
            replyTo: replyTo,
            deliveryStates: Dictionary(conversation.participants.map { ($0.fingerprint, DeliveryState.queued) }) { first, _ in first }
        )
        let items = try sealedItems(for: Event(message: message, in: conversation), to: conversation.participants, priority: .high)
        try await store.add(message)
        for item in items {
            await outbox.add(item)
        }
        log.info("Sent \(redacted: message.id) to \(conversation.participants.count) participants")
        return message
    }

    /// Sends a message again to the participants it failed to reach.
    ///
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message, and
    ///   ``MessagingError/notEditable`` when it isn't one this device sent, or it was deleted.
    public func resend(_ id: Message.ID) async throws {
        let message = try await requireOwnMessage(id)
        let conversation = try await requireConversation(message.conversationID)
        let failed = conversation.participants.filter { participant in
            if case .failed = message.deliveryStates[participant.fingerprint] { return true }
            return false
        }
        guard !failed.isEmpty else { return }
        let items = try sealedItems(for: Event(message: message, in: conversation), to: failed, priority: .high)
        try await store.update(id) { message in
            for participant in failed {
                message.deliveryStates[participant.fingerprint] = .queued
            }
            return true
        }
        for item in items {
            await outbox.add(item)
        }
    }

    /// Changes the text of a message this device sent, here and for everyone.
    ///
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/emptyMessage`` for text with nothing to show, ``MessagingError/messageNotFound``
    ///   when the store holds no such message, and ``MessagingError/notEditable`` when it isn't one this device sent,
    ///   or it was deleted.
    @discardableResult
    public func edit(_ id: Message.ID, text: String) async throws -> Message {
        guard !text.allSatisfy(\.isWhitespace) else { throw MessagingError.emptyMessage }
        let message = try await requireOwnMessage(id)
        let conversation = try await requireConversation(message.conversationID)
        let date = now()
        let event = Event(id: Message.ID().rawValue, group: conversation.group, date: date, content: .edit(id, text: text))
        let items = try sealedItems(for: event, to: conversation.participants, priority: .normal)
        let edited = try await store.update(id) { message in
            message.body.text = text
            message.editDate = date
            return true
        } ?? message
        for item in items {
            await outbox.add(item)
        }
        return edited
    }

    /// Deletes a message this device sent, for everyone: its body and reactions go, and it stays as a placeholder.
    ///
    /// Participants it hasn't reached yet are never sent it.
    ///
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message, and
    ///   ``MessagingError/notEditable`` when it isn't one this device sent, or it was deleted already. To remove a
    ///   message from this device alone, use ``MessageStore/removeMessage(_:)``.
    @discardableResult
    public func delete(_ id: Message.ID) async throws -> Message {
        let message = try await requireOwnMessage(id)
        let conversation = try await requireConversation(message.conversationID)
        var reached: [PublicIdentity] = []
        for participant in conversation.participants {
            switch message.deliveryStates[participant.fingerprint] {
            case .accepted, .delivered, .read:
                reached.append(participant)
            default:
                await outbox.cancel(id.rawValue, to: participant.destination)
            }
        }
        let event = Event(id: Message.ID().rawValue, group: conversation.group, date: now(), content: .deletion(id))
        let items = try sealedItems(for: event, to: reached, priority: .normal)
        let deleted = try await store.update(id) { message in
            message.markDeleted()
            return true
        } ?? message
        for item in items {
            await outbox.add(item)
        }
        return deleted
    }

    /// Reacts to a message, replacing this device's reaction to it, or takes the reaction back.
    ///
    /// - Parameters:
    ///   - id: The message.
    ///   - emoji: The reaction, at most 64 bytes of UTF-8, or nil to take it back.
    /// - Returns: The message as stored.
    /// - Throws: ``MessagingError/messageNotFound`` when the store holds no such message, ``MessagingError/notEditable``
    ///   when it was deleted, and ``MessagingError/malformedPayload`` for an empty or overlong reaction.
    @discardableResult
    public func react(to id: Message.ID, with emoji: String?) async throws -> Message {
        if let emoji, emoji.isEmpty || emoji.utf8.count > Event.maximumEmojiByteCount {
            throw MessagingError.malformedPayload
        }
        guard let message = try await store.loadMessage(id) else { throw MessagingError.messageNotFound }
        guard !message.isDeleted else { throw MessagingError.notEditable }
        let conversation = try await requireConversation(message.conversationID)
        let date = now()
        let event = Event(id: Message.ID().rawValue, group: conversation.group, date: date, content: .reaction(id, emoji: emoji))
        let items = try sealedItems(for: event, to: conversation.participants, priority: .normal)
        let author = identity.fingerprint
        let reacted = try await store.update(id) { message in
            message.setReaction(emoji, by: author, at: date)
        } ?? message
        for item in items {
            await outbox.add(item)
        }
        return reacted
    }

    /// Marks a conversation read up to and including a message, and, as the ``ReceiptPolicy`` allows, tells each
    /// author which of their messages were read.
    ///
    /// - Returns: The messages this marked read, oldest first.
    /// - Throws: ``MessagingError/messageNotFound`` when the message isn't in the conversation.
    @discardableResult
    public func markRead(in conversationID: Conversation.ID, through message: Message.ID) async throws -> [Message] {
        let read = try await store.markRead(in: conversationID, through: message)
        guard receiptPolicy.sendsReadReceipts, !read.isEmpty,
              let conversation = try await store.loadConversation(conversationID)
        else { return read }
        var idsByAuthor: [Fingerprint: [String]] = [:]
        for message in read where !message.isDeleted {
            idsByAuthor[message.author, default: []].append(message.id.rawValue)
        }
        for (author, ids) in idsByAuthor {
            guard let person = conversation.participant(author) else { continue }
            await sendReceipt(.read, for: ids, to: person)
        }
        return read
    }

    // MARK: Following the outbox

    /// Records an outbox update in the participant's delivery state; a receipt this messenger sent leaves the
    /// outbox once a transport took it.
    func apply(_ update: Outbox.Update) async {
        let key = ItemKey(id: update.id, destination: update.destination)
        if receiptItems.contains(key) {
            switch update.state {
            case .queued, .sending:
                return
            case .accepted:
                receiptItems.remove(key)
                await outbox.cancel(update.id, to: update.destination)
            case .failed, .delivered, .read:
                receiptItems.remove(key)
            }
            return
        }
        guard let participant = try? Fingerprint(hexEncoded: update.destination),
              let id = Message.ID(validating: update.id)
        else { return }
        do {
            try await store.update(id) { message in
                message.mergeDeliveryState(update.state, for: participant)
            }
        } catch {
            log.error("Couldn't record the state of \(redacted: update.id): \(error)")
        }
    }

    /// Hands the outbox again the messages stored as queued, in case the last run stopped before it added them. The
    /// outbox leaves those it holds as they are.
    private func resumeQueuedMessages() async {
        do {
            for message in try await store.loadUndeliveredMessages() where !message.isDeleted {
                guard let conversation = try await store.loadConversation(message.conversationID) else { continue }
                let queued = conversation.participants.filter { message.deliveryStates[$0.fingerprint] == .queued }
                guard !queued.isEmpty else { continue }
                for item in try sealedItems(for: Event(message: message, in: conversation), to: queued, priority: .high) {
                    await outbox.add(item)
                }
            }
        } catch {
            log.error("Couldn't resume queued messages: \(error)")
        }
    }

    // MARK: Helpers

    /// Sends a receipt for the events with `ids` to `person`, in as many receipts as it takes.
    func sendReceipt(_ receipt: Outbox.Receipt, for ids: [String], to person: PublicIdentity) async {
        var remaining = ids[...]
        while !remaining.isEmpty {
            let chunk = Array(remaining.prefix(Event.maximumAcknowledgedCount))
            remaining = remaining.dropFirst(chunk.count)
            let date = now()
            let event = Event(id: Message.ID().rawValue, group: nil, date: date, content: .receipt(receipt, ids: chunk))
            do {
                guard let item = try sealedItems(
                    for: event,
                    to: [person],
                    priority: receipt == .read ? .low : .normal,
                    expirationDate: date.addingTimeInterval(Self.receiptLifetime)
                ).first else { continue }
                receiptItems.insert(ItemKey(id: item.id, destination: item.destination))
                await outbox.add(item)
            } catch {
                log.error("Couldn't send a receipt: \(error)")
            }
        }
    }

    /// The outbox items that carry `event`, sealed to each of `recipients`.
    func sealedItems(
        for event: Event,
        to recipients: [PublicIdentity],
        priority: Outbox.Priority,
        expirationDate: Date? = nil
    ) throws -> [Outbox.Item] {
        guard !recipients.isEmpty else { return [] }
        let bytes = try event.encoded()
        return try recipients.map { recipient in
            Outbox.Item(
                id: event.id,
                destination: recipient.destination,
                payload: try identity.seal(bytes, to: recipient),
                priority: priority,
                expirationDate: expirationDate
            )
        }
    }

    private func requireConversation(_ id: Conversation.ID) async throws -> Conversation {
        guard let conversation = try await store.loadConversation(id) else { throw MessagingError.conversationNotFound }
        return conversation
    }

    /// The message with `id`, which this device sent and didn't delete.
    private func requireOwnMessage(_ id: Message.ID) async throws -> Message {
        guard let message = try await store.loadMessage(id) else { throw MessagingError.messageNotFound }
        guard message.direction == .outgoing, message.author == identity.fingerprint, !message.isDeleted else {
            throw MessagingError.notEditable
        }
        return message
    }
}

/// An outbox item's key: its ID and destination.
struct ItemKey: Hashable, Sendable {
    var id: String
    var destination: String
}

/// An event's key among those received: who sent it, and its ID.
struct EventKey: Hashable, Sendable {
    var sender: Fingerprint
    var id: String
}

extension PublicIdentity {
    /// The outbox destination of items for this identity: its fingerprint in hexadecimal.
    var destination: String {
        fingerprint.destination
    }
}

extension Fingerprint {
    /// The outbox destination of items for the identity with this fingerprint: the fingerprint in hexadecimal.
    var destination: String {
        hexEncodedString()
    }
}

extension Conversation {
    /// The group's identifier, or nil for a conversation with one person.
    var group: String? {
        if case .group(let id) = id { return id }
        return nil
    }
}

extension Event {
    /// The event that carries `message` in `conversation`.
    init(message: Message, in conversation: Conversation) {
        self.init(
            id: message.id.rawValue,
            group: conversation.group,
            date: message.sentDate,
            content: .message(message.body, replyTo: message.replyTo)
        )
    }
}

extension Message {
    /// Deletes the message for everyone: its body and reactions go.
    mutating func markDeleted() {
        isDeleted = true
        body = Body(text: "")
        reactions = []
    }

    /// Sets `author`'s reaction to `emoji`, or takes it back for nil, unless theirs is as recent already.
    ///
    /// - Returns: Whether anything changed.
    mutating func setReaction(_ emoji: String?, by author: Fingerprint, at date: Date) -> Bool {
        let index = reactions.firstIndex { $0.author == author }
        if let index {
            guard reactions[index].date < date else { return false }
            reactions.remove(at: index)
        }
        if let emoji {
            reactions.append(Reaction(author: author, emoji: emoji, date: date))
        }
        return index != nil || emoji != nil
    }

    /// Merges `state` into `participant`'s delivery state, for a participant the message went to.
    ///
    /// - Returns: Whether the state changed.
    mutating func mergeDeliveryState(_ state: DeliveryState, for participant: Fingerprint) -> Bool {
        guard direction == .outgoing, let current = deliveryStates[participant] else { return false }
        let merged = current.merging(state)
        guard merged != current else { return false }
        deliveryStates[participant] = merged
        return true
    }
}
