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
                let event = Event(message: message, in: conversation)
                for item in try sealedItems(for: event, to: queued, priority: .high) {
                    await outbox.add(item)
                }
            }
        } catch {
            log.error("Couldn't resume queued messages: \(error)")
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
            content: .message(message.body, replyTo: message.replyTo)
        )
    }
}
