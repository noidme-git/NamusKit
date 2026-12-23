import NamusKitCore

/// A conversation as the chat screens read it, in the app's own identifiers: whether it's with one person or a group,
/// who the person is, what it's about, and whether it's a request.
///
/// The app's ``ConversationService`` makes these from wherever it keeps its conversations, a messaging kit or a server
/// of its own. The screens compare and hand back its identifiers and never show them: they name the conversation and
/// its people through the app.
///
/// ```swift
/// let chat = ConversationRecord(id: ConversationRecord.ID(rawValue: "c-1")!, kind: .direct, person: seller)
/// ```
public struct ConversationRecord: Sendable, Hashable, Identifiable {
    /// A conversation's identifier, as the app names it: any text but the empty one.
    ///
    /// It's kept on this device, so it may be longer than an identifier sent to other devices, as one made of a
    /// person's key and the identifier of what the conversation is about is. It's compared and handed back, never
    /// shown, and a log writes it only redacted.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The app's text for the conversation: never empty.
        public let rawValue: String

        /// Creates a conversation's identifier from the app's text for it; nil for empty text.
        public init?(rawValue: String) {
            guard IdentifierLimits.device.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// What a conversation is about, by the app's own identifier for it, such as an item for sale or an order.
    ///
    /// It goes to other devices with the conversation's messages, so it holds 1 to 128 bytes of UTF-8. It's an
    /// identifier, not a title: the app shows what it names, and a log writes it only redacted.
    public struct Subject: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The app's text for the subject: 1 to 128 bytes of UTF-8.
        public let rawValue: String

        /// Creates a subject from the app's text for it; nil for empty text, or text longer than 128 bytes of UTF-8.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// Whether a conversation is with one other person or with a group.
    public enum Kind: Sendable, Hashable {
        /// With one other person.
        case direct
        /// With a group of people, whose messages name their authors.
        case group
    }

    /// The conversation's identifier.
    public var id: ID
    /// Whether it's with one other person or with a group.
    public var kind: Kind
    /// The other person in a direct conversation; nil in a group's.
    public var person: PersonID?
    /// What it's about; nil for nothing in particular.
    public var subject: Subject?
    /// The name the conversation gives itself, as a group's does, to show as it is; nil to name it by its people.
    public var title: String?
    /// Whether it's a request: someone the person doesn't know started it, and they haven't accepted it yet.
    public var isRequest: Bool
    /// Whether the person archived it.
    public var isArchived: Bool

    /// Creates a conversation's record.
    ///
    /// - Parameters:
    ///   - id: The conversation's identifier.
    ///   - kind: Whether it's with one other person or with a group.
    ///   - person: The other person in a direct conversation; none by default.
    ///   - subject: What it's about; nothing in particular by default.
    ///   - title: The name it gives itself; none by default.
    ///   - isRequest: Whether it's a request the person hasn't accepted; false by default.
    ///   - isArchived: Whether the person archived it; false by default.
    public init(
        id: ID,
        kind: Kind,
        person: PersonID? = nil,
        subject: Subject? = nil,
        title: String? = nil,
        isRequest: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.person = person
        self.subject = subject
        self.title = title
        self.isRequest = isRequest
        self.isArchived = isArchived
    }
}
