import Foundation

/// Something an app wants found: a message, a note, a contact, a file.
///
/// A document has an ID that's unique in its index, a kind, text in three fields, and a date. Saving a document with
/// the ID of one the index holds replaces that one, whatever their kinds: when documents of different kinds can have
/// the same IDs, as a message and a contact numbered by their own stores can, give each kind's IDs a prefix of its
/// own, such as "contact:42".
///
/// ```swift
/// let document = SearchDocument(
///     id: message.id,
///     kind: .message,
///     container: message.conversationID,
///     body: message.text,
///     keywords: [message.senderName],
///     date: message.sentAt
/// )
/// try await index.save(document)
/// ```
///
/// Matches in the title count most, then those in the keywords, then those in the body. A result shows the title
/// whole and a snippet of the body; keywords are only searched.
public struct SearchDocument: Identifiable, Sendable, Hashable {
    /// What sort of thing a document is, such as a message or a contact.
    ///
    /// An app names its kinds once, as static members, and searches and removals can be limited to some of them:
    ///
    /// ```swift
    /// extension SearchDocument.Kind {
    ///     static let message: Self = "message"
    ///     static let contact: Self = "contact"
    /// }
    /// ```
    public struct Kind: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
        /// The kind's name, as the index stores it.
        public let rawValue: String

        /// Creates a kind from its name.
        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        /// Creates a kind from its name, written as a string literal.
        public init(stringLiteral value: String) {
            rawValue = value
        }

        /// The kind's name.
        public var description: String {
            rawValue
        }
    }

    /// The document's ID, unique in its index across every kind: one ID is one document, which a save replaces and a
    /// removal takes out, whatever its kind.
    public var id: String

    /// What sort of thing the document is.
    public var kind: Kind

    /// What the document is in, such as a conversation or a folder, or nil when it isn't in anything.
    ///
    /// Searches and removals can be limited to the documents in some containers.
    public var container: String?

    /// A short name for the document, such as a note's title or a contact's name. Its matches count most, and a result
    /// shows it whole.
    public var title: String

    /// The document's text, such as a message or a note. A result shows a snippet of it around the first match.
    public var body: String

    /// More words the document is found by but doesn't show, such as a sender's name, tags or file names.
    public var keywords: [String]

    /// When the document was written or last changed. Among equally good matches, newer documents come first.
    public var date: Date

    /// Creates a document.
    ///
    /// - Parameters:
    ///   - id: The document's ID, unique in its index.
    ///   - kind: What sort of thing the document is.
    ///   - container: What the document is in, such as a conversation, or nil.
    ///   - title: A short name for the document; empty by default.
    ///   - body: The document's text; empty by default.
    ///   - keywords: More words the document is found by but doesn't show; none by default.
    ///   - date: When the document was written or last changed.
    public init(
        id: String,
        kind: Kind,
        container: String? = nil,
        title: String = "",
        body: String = "",
        keywords: [String] = [],
        date: Date
    ) {
        self.id = id
        self.kind = kind
        self.container = container
        self.title = title
        self.body = body
        self.keywords = keywords
        self.date = date
    }
}
