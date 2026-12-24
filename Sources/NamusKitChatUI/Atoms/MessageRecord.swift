import Foundation
import NamusKitCore
import NamusKitUI

/// A message as the chat screens read it, in the app's own identifiers: who wrote it and when, what it says, and what
/// happened to it since.
///
/// The app's ``ConversationService`` makes these from wherever it keeps its messages. A message is named by its
/// ``Key``: its conversation, its author and its identifier, since an identifier is unique only among one author's
/// messages in a conversation.
///
/// It carries two dates. ``sentDate`` is the author's time, what its bubble shows, and what the edit and deletion
/// windows count from. ``historyDate`` is its place in the conversation, which orders it among the others and decides
/// its day: a sender's clock that runs behind may date a reply before the question it answers, and its place in history
/// still comes after.
///
/// ```swift
/// let message = MessageRecord(
///     key: MessageRecord.Key(conversationID: chat.id, author: seller, id: MessageRecord.ID(rawValue: "m-1")!),
///     direction: .incoming,
///     sentDate: sent,
///     body: MessageRecord.Body(text: "Still available")
/// )
/// ```
public struct MessageRecord: Sendable, Hashable {
    /// A message's identifier, as its author's device picked it: any text but the empty one.
    ///
    /// It's unique only among one author's messages in a conversation, so the screens name a message by its ``Key``.
    /// A reply names the message it answers by this identifier alone, in the same conversation. It's compared and
    /// handed back, never shown, and a log writes it only redacted.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text: never empty.
        public let rawValue: String

        /// Creates a new, random identifier, for a message made on this device.
        public init() {
            self = .random()
        }

        /// Creates a message's identifier from its text; nil for empty text.
        public init?(rawValue: String) {
            guard IdentifierLimits.device.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// What names a message on this device: its conversation, its author and its identifier.
    ///
    /// Every action the screens take on a message names it by its key, so a message another author sent with the same
    /// identifier is never acted on in its place.
    public struct Key: Sendable, Hashable, CustomStringConvertible {
        /// The conversation the message is in.
        public var conversationID: ConversationRecord.ID
        /// Who wrote it.
        public var author: PersonID
        /// Its identifier among its author's messages in the conversation.
        public var id: ID

        /// Creates a message's key.
        ///
        /// - Parameters:
        ///   - conversationID: The conversation the message is in.
        ///   - author: Who wrote it.
        ///   - id: Its identifier.
        public init(conversationID: ConversationRecord.ID, author: PersonID, id: ID) {
            self.conversationID = conversationID
            self.author = author
            self.id = id
        }

        /// The key's three parts, each after its length in bytes of UTF-8, so no two keys share a description: what a
        /// log writes redacted.
        public var description: String {
            [conversationID.rawValue, author.rawValue, id.rawValue]
                .map { "\($0.utf8.count):\($0)" }
                .joined(separator: " ")
        }
    }

    /// Whether the person viewing wrote a message, or someone else did.
    public enum Direction: Sendable, Hashable {
        /// Someone else wrote it.
        case incoming
        /// The person viewing wrote it, on this device or another of theirs.
        case outgoing
    }

    /// What names the message: its conversation, author and identifier.
    public var key: Key
    /// Whether the person viewing wrote it, or someone else did.
    public var direction: Direction
    /// When its author sent it, by their clock: what its bubble shows, and what the edit and deletion windows count
    /// from.
    public var sentDate: Date
    /// Its place in the conversation's history, which orders it among the other messages and decides its day.
    public var historyDate: Date
    /// What it says now, after any edit; empty once it's deleted.
    public var body: Body
    /// The message of the same conversation it replies to, by the identifier the reply names; nil for none.
    public var inReplyTo: ID?
    /// Whether its author edited it.
    public var isEdited: Bool
    /// Whether its author deleted it for everyone: it stays as a placeholder that shows nothing of it.
    public var isDeleted: Bool
    /// Its reactions: at most one from each person.
    public var reactions: [Reaction]
    /// For a message the person viewing wrote, how far it has got, as a whole: in a group, as far as its least
    /// advanced member, and failed once it failed to reach any one member, though others may have it. Nil for someone
    /// else's.
    public var status: DeliveryStatus?
    /// For someone else's message, whether the person viewing has read it.
    public var isRead: Bool

    /// Creates a message's record.
    ///
    /// - Parameters:
    ///   - key: What names it: its conversation, author and identifier.
    ///   - direction: Whether the person viewing wrote it.
    ///   - sentDate: When its author sent it, by their clock.
    ///   - historyDate: Its place in the conversation's history; its sent date by default.
    ///   - body: What it says.
    ///   - inReplyTo: The message of the same conversation it replies to; none by default.
    ///   - isEdited: Whether its author edited it; false by default.
    ///   - isDeleted: Whether its author deleted it for everyone; false by default.
    ///   - reactions: Its reactions; none by default.
    ///   - status: For a message the person wrote, how far it has got; none by default.
    ///   - isRead: For someone else's message, whether the person has read it; false by default.
    public init(
        key: Key,
        direction: Direction,
        sentDate: Date,
        historyDate: Date? = nil,
        body: Body,
        inReplyTo: ID? = nil,
        isEdited: Bool = false,
        isDeleted: Bool = false,
        reactions: [Reaction] = [],
        status: DeliveryStatus? = nil,
        isRead: Bool = false
    ) {
        self.key = key
        self.direction = direction
        self.sentDate = sentDate
        self.historyDate = historyDate ?? sentDate
        self.body = body
        self.inReplyTo = inReplyTo
        self.isEdited = isEdited
        self.isDeleted = isDeleted
        self.reactions = reactions
        self.status = status
        self.isRead = isRead
    }
}

extension MessageRecord {
    /// Whether the person's own message is known to have reached nobody in a conversation of `kind`: it failed to send
    /// in a direct conversation, whose one other person never got it.
    ///
    /// A group's message that failed may have reached some members, as its ``status`` is its least advanced member's,
    /// so it isn't known to have reached nobody; sending it again goes only to those it missed.
    func reachedNobody(in kind: ConversationRecord.Kind) -> Bool {
        status == .failed && kind == .direct
    }
}
