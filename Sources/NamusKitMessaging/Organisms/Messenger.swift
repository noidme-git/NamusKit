import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync

/// Sends and receives the messages of a person's conversations: seals what goes out to each recipient and hands it to
/// an outbox, opens what comes in, keeps both in a ``MessageStore``, and follows receipts to the delivery state each
/// message shows.
///
/// - **One conversation per person.** Everything to or from a person lands in the conversation keyed by their
///   fingerprint, whichever transport carried it. A message from someone new starts that conversation, as the app's
///   sender policy allows (see ``SenderDecision``). A messenger made to file by subject keeps a thread with them for
///   each ``Conversation/Subject`` too (see ``ConversationFiling``).
/// - **Going out.** Each message, edit, deletion or reaction is sealed with NamusKitIdentity to each recipient: the
///   conversation's person, or the group's members but this device, as the ``GroupMembership`` says now. It's added
///   to the ``NamusKitSync/Outbox`` as one item per recipient, whose destination is their fingerprint in hexadecimal,
///   so the app's transports look up where to carry it by that. The outbox's states drive each recipient's
///   ``Message/deliveryStates``.
/// - **Coming in.** ``receive(_:)`` opens sealed data, which proves who sent it, asks the sender policy, decodes it,
///   and drops copies that arrive twice. It answers what arrived with a delivery receipt, and ``markRead(through:)``
///   sends read receipts as the ``ReceiptPolicy`` allows.
/// - **Groups.** A group's members come from the ``GroupMembership``, the app's one owner of them, never from the
///   store. What a group's member sends is taken in while the group admits them: as a member, or for a short while
///   after they leave. Someone taken out stops counting for the messages that haven't reached everyone: their copies
///   leave the outbox.
/// - **Receipts.** Receipts count only from the recipients a message went to, and are merged with the outbox's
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
        /// ``GroupMembership`` doesn't hold, or doesn't admit its sender to, yet. It waits unanswered, and in memory
        /// alone, and it's answered once it's taken in. Should this device forget it, as on a relaunch, it comes again
        /// only if the sender's outbox sends it again: when it went over a link that doesn't keep what it accepts, or
        /// when that outbox's policy sets a redelivery delay (NamusKitSync's `Outbox.Policy.redeliveryDelay`).
        case deferred
        /// Receipts moved these messages on; empty when none of them changed what a message shows.
        case receipts([Message])
        /// A copy of something received already, or of a message removed from this device since. Or a message kept
        /// out unanswered, so its sender sees it fail: one sent too long ago to tell from such a copy, or one that
        /// arrives before a retention cutoff an app set later than now.
        case duplicate
        /// A change that's no newer than what the message shows already, or to a message removed from this device or
        /// kept out of it, which never comes.
        case unchanged
        /// The sender policy refuses the sender, or it's for a group this device isn't a member of, or the messenger
        /// was made without a ``GroupMembership``: nothing was kept, and nothing answered.
        case refused
        /// Something a newer version of this kit sends, which this one skips.
        case unknown
    }

    let identity: Identity
    let store: MessageStore
    let outbox: Outbox
    let groups: (any GroupMembership)?
    /// How what a person sends is filed: in one conversation with them, or by subject.
    let filing: ConversationFiling
    /// The kind of part the app sends offers as, the one the messenger was made with: a message with such a part is a
    /// step of an offer, which no edit changes. Whatever reads this messenger's messages as offers, such as a screen's
    /// service over it, reads them in this kind, so the app names its kind once, here.
    public nonisolated let offerKind: Message.Part.Kind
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
    /// The tasks that follow the outbox's updates and the groups' members.
    var followTasks: [Task<Void, Never>] = []

    /// How long a receipt waits for a transport before it's given up on.
    static let receiptLifetime: TimeInterval = 3 * 86_400

    /// Creates a messenger. It follows the outbox from ``start()``.
    ///
    /// - Parameters:
    ///   - identity: This device's identity: it seals what goes out and opens what comes in.
    ///   - store: Where conversations and messages are kept.
    ///   - outbox: Where what goes out waits until it gets there. Give the messenger an outbox of its own, or one
    ///     whose other items don't use the recipients' fingerprints as destinations.
    ///   - groups: Who is in each group, which the messenger follows from ``start()``; nil, the default, for a
    ///     messenger that takes part in no group, which turns down what arrives for one.
    ///   - filing: How what a person sends is filed: in one conversation with them, the default, or in a thread for
    ///     each subject it names.
    ///   - offerKind: The kind of part the app sends offers as, ``Message/Offer/defaultKind`` unless it names its own.
    ///     A message with such a part is a step of an offer, which is answered or withdrawn but never edited: the
    ///     messenger edits none, and takes in no edit of one.
    ///   - receiptPolicy: Which receipts are sent; read receipts on by default.
    ///   - now: The clock messages and receipts are dated by.
    ///   - log: Where the messenger writes what it sends, receives and decides, under "messaging", with identifiers
    ///     redacted and never a message's text, a reaction or a name.
    ///   - senderPolicy: Decides, for each sender, whether what they send is taken in, held as a request, or
    ///     refused; by default everyone is accepted. Asked for everything that arrives, so keep it quick.
    public init(
        identity: Identity,
        store: MessageStore,
        outbox: Outbox,
        groups: (any GroupMembership)? = nil,
        filing: ConversationFiling = .perPerson,
        offerKind: Message.Part.Kind = Message.Offer.defaultKind,
        receiptPolicy: ReceiptPolicy = ReceiptPolicy(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled,
        senderPolicy: @escaping @Sendable (PublicIdentity) async -> SenderDecision = { _ in .accept }
    ) {
        self.identity = identity
        self.store = store
        self.outbox = outbox
        self.groups = groups
        self.filing = filing
        self.offerKind = offerKind
        self.receiptPolicy = receiptPolicy
        self.senderPolicy = senderPolicy
        self.now = now
        var log = log
        log.category = "messaging"
        self.log = log
    }

    deinit {
        for task in followTasks {
            task.cancel()
        }
    }

    // MARK: Running

    /// Starts following the outbox, so each recipient's delivery state follows it, and the groups' members, so events
    /// held for a group are taken in once it admits their sender, and someone taken out of a group no longer holds
    /// back the messages that haven't reached everyone; then does the same once for what changed while it wasn't
    /// following, and hands the outbox again any message the last run stored but didn't get to add to it. Calling it
    /// again does nothing.
    public func start() async {
        guard !isStarted else {
            log.debug("Following the outbox already: the start does nothing")
            return
        }
        // Set before the first suspension, so a second call made meanwhile returns at once.
        isStarted = true
        let updates = await outbox.updates()
        let groupChanges = await groupUpdates()
        // Stopped, or stopped and started again, while this waited: the later start follows.
        guard isStarted, followTasks.isEmpty else {
            log.debug("Stopped or started again while the start waited: this one does nothing")
            return
        }
        followTasks = [
            Task { [weak self] in
                for await update in updates {
                    guard let self else { return }
                    await self.apply(update)
                }
            }
        ]
        if let groupChanges {
            followTasks.append(Task { [weak self] in
                for await changed in groupChanges {
                    guard let self else { return }
                    for group in changed.sorted() {
                        await self.groupChanged(group)
                    }
                }
            })
        }
        log.info("Started following the outbox, and the groups' members \(groupChanges != nil)")
        await resumeQueuedMessages()
        for group in heldEvents.groups.sorted() {
            await releaseHeldEvents(for: group)
        }
    }

    /// Stops following the outbox and the groups' members. The outbox goes on sending; states it reports meanwhile
    /// aren't recorded.
    public func stop() {
        guard isStarted else {
            log.debug("Not following the outbox: the stop does nothing")
            return
        }
        isStarted = false
        for task in followTasks {
            task.cancel()
        }
        followTasks = []
        log.info("Stopped following the outbox and the groups' members")
    }

    /// The groups whose members change from now on; nil, with a line saying why, when the messenger takes part in no
    /// group or can't follow them.
    private func groupUpdates() async -> AsyncStream<Set<String>>? {
        guard let groups else { return nil }
        do {
            return try await groups.updates()
        } catch {
            log.error("Couldn't follow the groups' members: \(error)")
            return nil
        }
    }

    /// Changes which receipts are sent from now on, as when the person changes the setting. Messages read before
    /// aren't reported afterwards.
    public func setReceiptPolicy(_ policy: ReceiptPolicy) {
        guard policy != receiptPolicy else { return }
        receiptPolicy = policy
        log.notice("""
            The receipt policy changed: sends read receipts \(policy.sendsReadReceipts), reciprocal \
            \(policy.isReciprocal)
            """)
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

extension Messenger.Arrival {
    /// What arrived, without what it holds, for logs.
    var logName: String {
        switch self {
        case .message: "a new message"
        case .change: "a change"
        case .deferred: "held until what it needs arrives"
        case .receipts(let messages): "receipts moving \(messages.count) messages on"
        case .duplicate: "a copy"
        case .unchanged: "nothing newer"
        case .refused: "refused"
        case .unknown: "unknown"
        }
    }
}

extension Event {
    /// An event with a fresh ID in the conversation with `conversationID`: a change to a message.
    init(in conversationID: Conversation.ID, date: Date, content: Content) {
        self.init(
            id: Message.ID().rawValue,
            group: Self.group(of: conversationID),
            subject: conversationID.subject,
            date: date,
            content: content
        )
    }

    /// The event that carries `message`.
    init(message: Message) {
        self.init(
            id: message.id.rawValue,
            group: Self.group(of: message.conversationID),
            subject: message.conversationID.subject,
            date: message.sentDate,
            content: .message(message.body, inReplyTo: message.inReplyTo)
        )
    }

    /// What an event names as its group: the group's identifier, or nil for a conversation with one person.
    private static func group(of conversationID: Conversation.ID) -> String? {
        guard case .group(let group) = conversationID else { return nil }
        return group
    }
}
