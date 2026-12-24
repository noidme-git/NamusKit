import Foundation
import NamusKitCore

extension MessageRecord {
    /// What a message says: its words, the files it carries by reference, a step of an offer, and a part the app
    /// defines.
    public struct Body: Sendable, Hashable {
        /// The words; empty for files alone. With an ``offer`` or a ``part``, they're its fallback: what a screen shows
        /// that can't draw it, such as an inbox row, a notification or an app that doesn't know it.
        public var text: String
        /// The files it carries, by reference: the app keeps the files themselves.
        public var attachments: [Attachment]
        /// The step of an offer it carries, as the kit reads offers; nil for none. Its words are the step's sentence,
        /// as `OfferSummary.fallbackText(for:price:locale:)` writes it.
        public var offer: Offer?
        /// A part the app defines, such as a shared item; nil for none. An offer is the kit's own, in ``offer``.
        public var part: Part?

        /// Creates a body.
        ///
        /// - Parameters:
        ///   - text: The words; empty for files alone, and the fallback of an offer or a part.
        ///   - attachments: The files it carries; none by default.
        ///   - offer: The step of an offer it carries; none by default.
        ///   - part: A part the app defines; none by default.
        public init(text: String, attachments: [Attachment] = [], offer: Offer? = nil, part: Part? = nil) {
            self.text = text
            self.attachments = attachments
            self.offer = offer
            self.part = part
        }

        /// Whether there's nothing to show: no words beyond white space, no file, no offer and no part.
        public var isEmpty: Bool {
            attachments.isEmpty && offer == nil && part == nil && text.allSatisfy(\.isWhitespace)
        }
    }

    /// A file a message carries, by reference: what kind of file it is, how big, and the name its sender gave it.
    public struct Attachment: Sendable, Hashable {
        /// What the app finds the file by, to open and download it. It may be an address, so the kit's logs never
        /// write it.
        public var reference: String
        /// The file's content type, such as "image/jpeg".
        public var contentType: String
        /// The file's size in bytes; nil when it isn't known.
        public var byteCount: Int?
        /// The file's name as its sender gave it; nil for none. The kit's logs never write it.
        public var name: String?

        /// Creates an attachment.
        ///
        /// - Parameters:
        ///   - reference: What the app finds the file by.
        ///   - contentType: The file's content type.
        ///   - byteCount: The file's size in bytes; unknown by default.
        ///   - name: The file's name; none by default.
        public init(reference: String, contentType: String, byteCount: Int? = nil, name: String? = nil) {
            self.reference = reference
            self.contentType = contentType
            self.byteCount = byteCount
            self.name = name
        }
    }

    /// A part of a message the app defines, such as a shared item: its kind, the version of its payload's format, and
    /// the payload.
    ///
    /// The message's words are its fallback. An app's view draws the part when it knows the kind and the version, and
    /// shows the words otherwise, as an app that doesn't know the part does. The kit's logs write only that a message
    /// has a part, never its kind or payload.
    public struct Part: Sendable, Hashable {
        /// What kind of part it is, as the app names it, such as "item".
        public var kind: String
        /// The version of the payload's format, from 1.
        public var version: Int
        /// The payload, in the format the kind and the version name.
        public var payload: Data

        /// Creates a part.
        ///
        /// - Parameters:
        ///   - kind: What kind of part it is, as the app names it.
        ///   - version: The version of the payload's format, from 1.
        ///   - payload: The payload.
        public init(kind: String, version: Int, payload: Data) {
            self.kind = kind
            self.version = version
            self.payload = payload
        }
    }

    /// Someone's reaction to a message: one emoji, at most one from each person.
    public struct Reaction: Sendable, Hashable {
        /// Who reacted.
        public var author: PersonID
        /// The emoji.
        public var emoji: String
        /// When they reacted.
        public var date: Date

        /// Creates a reaction.
        ///
        /// - Parameters:
        ///   - author: Who reacted.
        ///   - emoji: The emoji.
        ///   - date: When they reacted.
        public init(author: PersonID, emoji: String, date: Date) {
            self.author = author
            self.emoji = emoji
            self.date = date
        }
    }
}
