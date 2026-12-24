import Foundation
import NamusKitCore

extension Conversation {
    /// What a conversation with one person is about, by the app's own identifier: an item, an order, a booking. Only
    /// the identifier travels; the app shows what it names its own way.
    ///
    /// A ``Messenger`` that files by subject (``ConversationFiling/perSubject``) keeps a thread with a person for each
    /// subject, beside the conversation with them about nothing in particular. It's 1 to 128 bytes of UTF-8, and coded
    /// as its text, checked as ``init(rawValue:)`` checks it.
    ///
    /// ```swift
    /// let order = Conversation.Subject(rawValue: "order-1042")!
    /// let thread = try await messenger.conversation(with: seller, about: order)
    /// ```
    public struct Subject: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The subject's text: the app's identifier for what the conversation is about.
        public let rawValue: String

        /// Creates a subject from the app's identifier; nil for empty text or text longer than 128 bytes of UTF-8.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// What the conversation is about: its subject, for a thread with one person about one; nil otherwise.
    public var subject: Subject? {
        id.subject
    }
}
