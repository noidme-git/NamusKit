import Foundation
import NamusKitCore

/// What a person reports: a person, an item, a message or a photo or video, by the identifier the app or its server
/// knows it by, with who made it and where it sits when they're known, and where a photo or video is kept.
///
/// A subject is `Identifiable` by its kind and identifier, so a screen can present a report form for it as it is, and
/// two subjects of one kind and identifier are one subject to report, whoever is said to own them.
///
/// ```swift
/// let subject = ReportSubject.message(messageID, in: conversationID, author: sender)
/// ```
///
/// Its identifiers and URL are personal data: code that logs writes them only redacted. Pure value code: it doesn't
/// log.
public struct ReportSubject: Sendable, Hashable, Codable, Identifiable {
    /// What kind of thing is reported.
    public var kind: Kind
    /// The thing's identifier: a person's, an item's address, a message's, or a photo's content hash.
    public var subjectID: ContentID
    /// Who made it, when known: the person for a person, an item's or photo's owner, a message's author.
    public var owner: PersonID?
    /// Where it sits, when it sits somewhere: the conversation a message is in, the item a photo belongs to.
    public var context: ContentID?
    /// Where a photo or video is kept, when that's known: the URL it's fetched from, such as its media server's. Nil
    /// for other subjects.
    public var url: URL?

    /// The subject's identity, its kind and identifier joined: the same for one thing whoever owns it and wherever it
    /// sits. Never shown.
    public var id: String {
        "\(kind.rawValue):\(subjectID.rawValue)"
    }

    private init(kind: Kind, subjectID: ContentID, owner: PersonID?, context: ContentID?, url: URL? = nil) {
        self.kind = kind
        self.subjectID = subjectID
        self.owner = owner
        self.context = context
        self.url = url
    }

    /// A person, who owns themself as a subject; nil when their identifier is longer than a subject's 128 bytes.
    ///
    /// - Parameter person: The person reported.
    public static func person(_ person: PersonID) -> ReportSubject? {
        ContentID(rawValue: person.rawValue).map {
            ReportSubject(kind: .person, subjectID: $0, owner: person, context: nil)
        }
    }

    /// An item, such as a listing or a post.
    ///
    /// - Parameters:
    ///   - id: The item's identifier or address.
    ///   - owner: Who posted it; nil when unknown.
    public static func item(_ id: ContentID, owner: PersonID?) -> ReportSubject {
        ReportSubject(kind: .item, subjectID: id, owner: owner, context: nil)
    }

    /// A message in a conversation.
    ///
    /// - Parameters:
    ///   - id: The message's identifier.
    ///   - conversation: The conversation it's in.
    ///   - author: Who wrote it.
    public static func message(_ id: ContentID, in conversation: ContentID, author: PersonID) -> ReportSubject {
        ReportSubject(kind: .message, subjectID: id, owner: author, context: conversation)
    }

    /// A photo or video, such as one on an item or in a profile.
    ///
    /// - Parameters:
    ///   - id: The photo's or video's identifier, such as its content hash.
    ///   - item: The item it belongs to; nil when it belongs to none.
    ///   - owner: Who posted it; nil when unknown.
    ///   - url: Where it's kept, the URL it's fetched from; nil when unknown, by default.
    public static func media(_ id: ContentID, in item: ContentID?, owner: PersonID?, url: URL? = nil) -> ReportSubject {
        ReportSubject(kind: .media, subjectID: id, owner: owner, context: item, url: url)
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
}
