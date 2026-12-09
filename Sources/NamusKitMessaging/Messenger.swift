import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync

/// Sends and receives the messages of a person's conversations: seals what goes out to each participant and hands it
/// to an outbox, opens what comes in, keeps both in a ``MessageStore``, and follows receipts to the delivery state
/// each message shows.
///
/// - **One conversation per person.** Everything to or from a person lands in the conversation keyed by their
///   fingerprint, whichever transport carried it. A message from someone new starts that conversation, as the app's
///   sender policy allows (see ``SenderDecision``).
/// - **Going out.** Each message, edit, deletion or reaction is sealed to each participant with NamusKitIdentity and
///   added to the ``NamusKitSync/Outbox`` as one item per participant. An item's destination is the participant's
///   fingerprint in hexadecimal, so the app's transports look up where to carry it by that. The outbox's states drive
///   each participant's ``Message/deliveryStates``.
/// - **Coming in.** ``receive(_:)`` opens sealed data, which proves who sent it, asks the sender policy, decodes it,
///   and drops copies that arrive twice. It answers what arrived with a delivery receipt, and
///   ``markRead(in:through:)`` sends read receipts as the ``ReceiptPolicy`` allows.
/// - **Receipts.** Receipts count only from the participants a message went to, and are merged with the outbox's
///   updates so that repeated, late and out-of-order ones never take a message back.
///
/// ```swift
/// let messenger = Messenger(identity: identity, store: store, outbox: outbox, log: log) { sender in
///     await contacts.contains(sender.fingerprint) ? .accept : .holdAsRequest
/// }
/// await messenger.start()
/// try await outbox.start()
///
/// let chat = try await messenger.conversation(with: contact)
/// try await messenger.send(Message.Body(text: "On my way"), in: chat.id)
///
/// // Wherever a transport delivers data for this device:
/// let arrival = try await messenger.receive(sealedData)
/// ```
///
/// Call ``start()`` before starting the outbox, so no update is missed.
///
/// A receipt this messenger sends leaves the outbox once a transport accepts it, so receipts don't wait days for
/// answers that never come. A receipt a transport that doesn't keep what it accepts took, such as a direct link that
/// then drops, is lost until the sender's outbox sends its item again, if its policy does, and a new receipt answers
/// it. After a relaunch, receipts the outbox still holds aren't known as receipts: they're sent, then stay in the
/// outbox until they expire, three days after they were made.
public actor Messenger {
    /// What ``receive(_:)`` did with what arrived.
    public enum Arrival: Sendable, Hashable {
        /// A new message, now in the store.
        case message(Message)
        /// An edit, a deletion or a reaction changed this message.
        case change(Message)
        /// Kept until what it needs arrives: a change to a message that hasn't come yet, or something for a group the
        /// store doesn't hold, or doesn't list its sender in, yet. A group's events wait unanswered, so the sender's
        /// outbox may send them again; save the group's conversation before its messages are due.
        case deferred
        /// Receipts moved these messages on; empty when none of them changed what a message shows.
        case receipts([Message])
        /// A copy of something received already, or of a message removed from this device since.
        case duplicate
        /// A change that's no newer than what the message shows already.
        case unchanged
        /// The sender policy refuses the sender: nothing was kept, and nothing answered.
        case refused
        /// Something a newer version of this kit sends, which this one skips.
        case unknown
    }

    let identity: Identity
    let store: MessageStore
    let outbox: Outbox
    let senderPolicy: @Sendable (PublicIdentity) async -> SenderDecision
    let now: @Sendable () -> Date
    let log: Log

    /// Which receipts are sent, and how others' read receipts count.
    public private(set) var receiptPolicy: ReceiptPolicy

    /// The receipts in the outbox, which leave it once a transport accepts them.
    var receiptItems: Set<ItemKey> = []
    /// The events received lately that aren't messages, by sender, to drop copies.
    var receivedEvents = DuplicateFilter<EventKey>(capacity: 10_000)
    /// Events waiting for a message or a group to arrive.
    var heldEvents = HeldEvents(maximumCount: 1_000, maximumByteCount: 8 << 20)
    /// Whether ``start()`` was called, and ``stop()`` not since.
    private var isStarted = false
    /// The tasks that follow the outbox's updates and the store's changes.
    var followTasks: [Task<Void, Never>] = []

    /// How long a receipt waits for a transport before it's given up on.
    static let receiptLifetime: TimeInterval = 3 * 86_400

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
    ///   - senderPolicy: Decides, for each sender, whether what they send is taken in, held as a request, or
    ///     refused; by default everyone is accepted. Asked for everything that arrives, so keep it quick.
    public init(
        identity: Identity,
        store: MessageStore,
        outbox: Outbox,
        receiptPolicy: ReceiptPolicy = ReceiptPolicy(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled,
        senderPolicy: @escaping @Sendable (PublicIdentity) async -> SenderDecision = { _ in .accept }
    ) {
        self.identity = identity
        self.store = store
        self.outbox = outbox
        self.receiptPolicy = receiptPolicy
        self.senderPolicy = senderPolicy
        self.now = now
        var log = log
        log.category = "messenger"
        self.log = log
    }

    deinit {
        for task in followTasks {
            task.cancel()
        }
    }

    // MARK: Running

    /// Starts following the outbox, so each participant's delivery state follows it, and the store, so events held
    /// for a group are taken in once its conversation is saved; and hands the outbox again any message the last run
    /// stored but didn't get to add to it. Calling it again does nothing.
    public func start() async {
        guard !isStarted else { return }
        // Set before the first suspension, so a second call made meanwhile returns at once.
        isStarted = true
        let updates = await outbox.updates()
        let changes = await store.updates()
        // Stopped, or stopped and started again, while this waited: the later start follows.
        guard isStarted, followTasks.isEmpty else { return }
        followTasks = [
            Task { [weak self] in
                for await update in updates {
                    guard let self else { return }
                    await self.apply(update)
                }
            },
            Task { [weak self] in
                for await change in changes {
                    guard let self else { return }
                    if case .conversationSaved(let conversation) = change, let group = conversation.group {
                        await self.releaseHeldEvents(for: group)
                    }
                }
            }
        ]
        await resumeQueuedMessages()
    }

    /// Stops following the outbox and the store. The outbox goes on sending; states it reports meanwhile aren't
    /// recorded.
    public func stop() {
        isStarted = false
        for task in followTasks {
            task.cancel()
        }
        followTasks = []
    }

    /// Changes which receipts are sent from now on, as when the person changes the setting. Messages read before
    /// aren't reported afterwards.
    public func setReceiptPolicy(_ policy: ReceiptPolicy) {
        receiptPolicy = policy
    }

    // MARK: Conversations

    /// The conversation with `person`, added to the store if it isn't there yet.
    public func conversation(with person: PublicIdentity) async throws -> Conversation {
        try await store.loadOrAdd(Conversation(with: person))
    }

    /// Accepts a conversation someone the app didn't know started: it's no longer a request, and the messages that
    /// arrived in it are answered with delivery receipts now. Does nothing for a conversation that isn't a request.
    ///
    /// - Throws: ``MessagingError/conversationNotFound`` when the store holds no such conversation.
    public func acceptRequest(_ id: Conversation.ID) async throws {
        guard var conversation = try await store.loadConversation(id) else {
            throw MessagingError.conversationNotFound
        }
        guard conversation.isRequest else { return }
        conversation.isRequest = false
        try await store.save(conversation)
        let ids = try await store.loadIncomingMessageIDs(in: id)
        guard let person = conversation.participants.first, !ids.isEmpty else { return }
        await sendReceipt(.delivered, for: ids.map(\.rawValue), to: person)
    }

    /// Removes a conversation and its messages from this device, and takes the messages that haven't reached
    /// everyone out of the outbox. Others keep their copies, and copies that arrive again stay out.
    public func removeConversation(_ id: Conversation.ID) async throws {
        for message in try await store.loadUndeliveredMessages(in: id) {
            await cancelUndelivered(message)
        }
        try await store.removeConversation(id)
        heldEvents.removeAll(in: id)
    }

    /// Removes a message from this device, the one ``MessageStore/loadMessage(_:)`` returns, and, for one sent from
    /// here, takes it out of the outbox for those it hasn't reached. Others keep their copies; to delete a message
    /// for everyone, use ``delete(_:)``.
    public func removeMessage(_ id: Message.ID) async throws {
        guard let message = try await store.loadMessage(id) else { return }
        await cancelUndelivered(message)
        try await store.removeMessage(message)
        _ = heldEvents.take(.message(message.conversationID, message.id))
    }

    /// Removes every message sent before `date`, in one conversation or in all of them, as for a setting that keeps
    /// messages for some days; messages sent from here that haven't reached everyone leave the outbox too.
    ///
    /// - Parameters:
    ///   - date: Messages sent before it are removed, and those that arrive later are dropped.
    ///   - conversationID: The conversation, or nil, the default, for every conversation.
    /// - Returns: How many messages were removed.
    @discardableResult
    public func removeMessages(sentBefore date: Date, in conversationID: Conversation.ID? = nil) async throws -> Int {
        for message in try await store.loadUndeliveredMessages(in: conversationID, sentBefore: date) {
            await cancelUndelivered(message)
        }
        return try await store.removeMessages(sentBefore: date, in: conversationID)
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
              let id = Message.ID(rawValue: update.id)
        else { return }
        do {
            try await store.update(id, by: identity.fingerprint) { message in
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
                let event = Event(message: message, in: conversation)
                for item in try sealedItems(for: event, to: queued, priority: .high) {
                    await outbox.add(item)
                }
            }
        } catch {
            log.error("Couldn't resume queued messages: \(error)")
        }
    }

    /// Takes a message sent from here out of the outbox for each participant it hasn't reached.
    private func cancelUndelivered(_ message: Message) async {
        guard message.direction == .outgoing else { return }
        for (participant, state) in message.deliveryStates where state < .delivered {
            await outbox.cancel(message.id.rawValue, to: participant.destination)
        }
    }
}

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
    /// An event with a fresh ID in `conversation`: a change to a message.
    init(conversation: Conversation, date: Date, content: Content) {
        self.init(id: Message.ID().rawValue, group: conversation.group, date: date, content: content)
    }

    /// The event that carries `message` in `conversation`.
    init(message: Message, in conversation: Conversation) {
        self.init(
            id: message.id.rawValue,
            group: conversation.group,
            date: message.sentDate,
            content: .message(message.body, inReplyTo: message.inReplyTo)
        )
    }
}
