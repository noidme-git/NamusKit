import NamusKitCore

/// What a person reports: a person, an item, a message or a photo or video, by the identifier the app or its server
/// knows it by, with who made it and where it sits when they're known.
///
/// A subject is `Identifiable` by its kind and identifier, so a screen can present a report form for it as it is, and
/// two subjects of one kind and identifier are one subject to report, whoever is said to own them.
///
/// ```swift
/// let subject = ReportSubject.message(messageID, in: conversationID, author: sender)
/// ```
///
/// Its identifiers are personal data: code that logs writes them only redacted. Pure value code: it doesn't log.
public struct ReportSubject: Sendable, Hashable, Codable, Identifiable {
    /// What kind of thing is reported.
    public var kind: Kind
    /// The thing's identifier: a person's, an item's address, a message's, or a photo's content hash.
    public var subjectID: ID
    /// Who made it, when known: the person for a person, an item's or photo's owner, a message's author.
    public var owner: PersonID?
    /// Where it sits, when it sits somewhere: the conversation a message is in, the item a photo belongs to.
    public var context: ID?

    /// The subject's identity, its kind and identifier joined: the same for one thing whoever owns it and wherever it
    /// sits. Never shown.
    public var id: String {
        "\(kind.rawValue):\(subjectID.rawValue)"
    }

    private init(kind: Kind, subjectID: ID, owner: PersonID?, context: ID?) {
        self.kind = kind
        self.subjectID = subjectID
        self.owner = owner
        self.context = context
    }

    /// A person, who owns themself as a subject; nil when their identifier is longer than a subject's 128 bytes.
    ///
    /// - Parameter person: The person reported.
    public static func person(_ person: PersonID) -> ReportSubject? {
        ID(rawValue: person.rawValue).map { ReportSubject(kind: .person, subjectID: $0, owner: person, context: nil) }
    }

    /// An item, such as a listing or a post.
    ///
    /// - Parameters:
    ///   - id: The item's identifier or address.
    ///   - owner: Who posted it; nil when unknown.
    public static func item(_ id: ID, owner: PersonID?) -> ReportSubject {
        ReportSubject(kind: .item, subjectID: id, owner: owner, context: nil)
    }

    /// A message in a conversation.
    ///
    /// - Parameters:
    ///   - id: The message's identifier.
    ///   - conversation: The conversation it's in.
    ///   - author: Who wrote it.
    public static func message(_ id: ID, in conversation: ID, author: PersonID) -> ReportSubject {
        ReportSubject(kind: .message, subjectID: id, owner: author, context: conversation)
    }

    /// A photo or video, such as one on an item or in a profile.
    ///
    /// - Parameters:
    ///   - id: The photo's or video's identifier, such as its content hash.
    ///   - item: The item it belongs to; nil when it belongs to none.
    ///   - owner: Who posted it; nil when unknown.
    public static func media(_ id: ID, in item: ID?, owner: PersonID?) -> ReportSubject {
        ReportSubject(kind: .media, subjectID: id, owner: owner, context: item)
    }
}

extension ReportSubject {
    /// What kind of thing a report is about.
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        /// A person.
        case person
        /// An item, such as a listing or a post.
        case item
        /// A message in a conversation.
        case message
        /// A photo or video.
        case media
    }

    /// The identifier of a reported thing or of where it sits, as the app or its server names it: 1 to 128 bytes of
    /// UTF-8, compared as it is and never shown. It's coded as that text.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The identifier's text.
        public let rawValue: String

        /// Creates an identifier from the app's or server's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
