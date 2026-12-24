import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitSync

/// A message in a conversation: who wrote it, when, what it says, and what happened to it since.
///
/// A ``Messenger`` makes the messages this device sends and records those it receives, and a ``MessageStore`` keeps
/// them. Make one yourself to import history or to show sample data.
public struct Message: Sendable, Hashable, Identifiable {
    /// A message's identifier: the same on every device that holds the message.
    ///
    /// The author picks it, so it's unique among one author's messages in a conversation: a store keeps a message by
    /// its conversation, its author and its ID, and a copy that arrives twice is recognised by all three. Receipts,
    /// replies, edits and reactions name a message by it.
    ///
    /// It's coded as its text, checked as ``init(rawValue:)`` checks it, so values an app keeps by message, such as a
    /// `[Message.ID: Int]`, are coded as an object keyed by the text.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text: 1 to 128 bytes of UTF-8.
        public let rawValue: String

        /// Creates a new, random identifier.
        public init() {
            self = .random()
        }

        /// Creates an identifier from its text, as one that came from elsewhere; nil for empty text or text longer
        /// than 128 bytes of UTF-8.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// Whether a message was written on this device or came from someone else.
    public enum Direction: Sendable, Hashable {
        /// Someone else wrote it.
        case incoming
        /// This device's person wrote it.
        case outgoing
    }

    /// What a message says: its text, the files it carries by reference, and a part the app defines.
    public struct Body: Sendable, Hashable {
        /// The text; empty for a message that only carries attachments. With a part, it's what stands for the part
        /// where it isn't understood, so it's never blank.
        public var text: String

        /// The files the message carries, by reference: a media kit or the app keeps the files themselves.
        public var attachments: [Attachment]

        /// A part the app defines, such as an offer, if any: an app that knows its kind and version shows it, and
        /// others show ``text``.
        public var part: Part?

        /// Creates a body.
        ///
        /// - Parameters:
        ///   - text: The text; empty for attachments alone. With a part, the text that stands for it.
        ///   - attachments: The files the message carries; none by default.
        ///   - part: A part the app defines; none by default.
        public init(text: String, attachments: [Attachment] = [], part: Part? = nil) {
            self.text = text
            self.attachments = attachments
            self.part = part
        }

        /// Whether there's nothing to send: no text beyond white space and no attachment, or a part without text to
        /// stand for it.
        public var isEmpty: Bool {
            text.allSatisfy(\.isWhitespace) && (attachments.isEmpty || part != nil)
        }
    }

    /// The message's identifier.
    public let id: ID

    /// The conversation the message is in.
    public var conversationID: Conversation.ID

    /// The fingerprint of whoever wrote the message.
    public var author: Fingerprint

    /// Whether the message was written here or came from someone else.
    public var direction: Direction

    /// When the author sent it, by their clock, or when it arrived if their clock ran ahead of this device's: the time
    /// to show with it.
    public var sentDate: Date

    /// Where it sits in its conversation's history, which is ordered by it: its sent date, but never earlier than the
    /// latest message its conversation held when it was added, so a message from a sender whose clock runs behind
    /// comes after those before it.
    public var historyDate: Date

    /// When this device took it in: when it arrived, or, for a message from here, when it was sent.
    ///
    /// Retention goes by it, so a message that arrives late is kept as long as one that arrived on time.
    public var receivedDate: Date

    /// What the message says now, after any edit. Empty once it's deleted.
    public var body: Body

    /// The message this one replies to, if any.
    public var inReplyTo: ID?

    /// When the author last edited the message, or nil when they never did.
    public var editDate: Date?

    /// Whether the author deleted the message for everyone. Its body and reactions are gone; it stays in the history
    /// as a placeholder.
    public var isDeleted: Bool

    /// The reactions to the message: at most one from each person, oldest first.
    public var reactions: [Reaction]

    /// When each person last took their reaction back, by their fingerprint: so that a reaction older than its
    /// take-back, arriving after it, doesn't come back.
    var reactionRemovals: [Fingerprint: Date] = [:]

    /// For a message sent from here, how far it has got to each participant, by their fingerprint. Empty for an
    /// incoming message.
    ///
    /// Each participant's state only moves forward once a receipt counts: repeated, late and out-of-order receipts and
    /// outbox updates are merged so that a delivered or read message never goes back. Someone taken out of a group
    /// before the message reached everyone leaves it: a ``Messenger`` drops their state, and their copy.
    public var deliveryStates: [Fingerprint: DeliveryState]

    /// For an incoming message, whether this device's person has read it. True for an outgoing message.
    public var isRead: Bool

    /// Creates a message.
    ///
    /// - Parameters:
    ///   - id: The identifier; a new random one by default.
    ///   - conversationID: The conversation it's in.
    ///   - author: The fingerprint of whoever wrote it.
    ///   - direction: Whether it was written here or came from someone else.
    ///   - sentDate: When it was sent.
    ///   - historyDate: Where it sits in its conversation's history; its sent date by default.
    ///     ``MessageStore/add(_:)`` sets it as it adds the message.
    ///   - receivedDate: When this device took it in; its sent date by default. ``MessageStore/add(_:)`` sets it as it
    ///     adds the message.
    ///   - body: What it says.
    ///   - inReplyTo: The message it replies to; none by default.
    ///   - editDate: When it was last edited; nil by default.
    ///   - isDeleted: Whether it was deleted for everyone; false by default.
    ///   - reactions: The reactions to it; none by default.
    ///   - deliveryStates: For an outgoing message, how far it has got to each participant; none by default.
    ///   - isRead: For an incoming message, whether it was read; by default, true for an outgoing message and false
    ///     for an incoming one.
    public init(
        id: ID = ID(),
        conversationID: Conversation.ID,
        author: Fingerprint,
        direction: Direction,
        sentDate: Date,
        historyDate: Date? = nil,
        receivedDate: Date? = nil,
        body: Body,
        inReplyTo: ID? = nil,
        editDate: Date? = nil,
        isDeleted: Bool = false,
        reactions: [Reaction] = [],
        deliveryStates: [Fingerprint: DeliveryState] = [:],
        isRead: Bool? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.author = author
        self.direction = direction
        self.sentDate = sentDate
        self.historyDate = historyDate ?? sentDate
        self.receivedDate = receivedDate ?? sentDate
        self.body = body
        self.inReplyTo = inReplyTo
        self.editDate = editDate
        self.isDeleted = isDeleted
        self.reactions = reactions
        self.deliveryStates = deliveryStates
        self.isRead = isRead ?? (direction == .outgoing)
    }

    /// Whether the author edited the message.
    public var isEdited: Bool {
        editDate != nil
    }

    /// For a message sent from here, the state to show for it as a whole: the least advanced of its participants'
    /// states, so a group message shows delivered once every member has it and read once every member read it.
    ///
    /// A failure counts as least advanced, so a message that failed to reach anyone shows it, and can be sent again.
    /// Nil for an incoming message, or an outgoing one with no participant.
    public var deliveryState: DeliveryState? {
        guard direction == .outgoing else { return nil }
        return DeliveryState.overall(of: deliveryStates.values)
    }
}
