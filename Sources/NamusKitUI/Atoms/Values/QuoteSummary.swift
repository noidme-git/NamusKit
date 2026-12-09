import SwiftUI

/// What a quote of an earlier item shows, above a reply or in the composer: who wrote it and a short part of it.
///
/// The app makes it from the item quoted. When that item isn't on the device, such as one that never arrived or was
/// cleared, the quote is ``Content/unavailable`` and carries nothing of it. An item its author deleted is still
/// available, as ``ContentKind/deleted``.
///
/// ```swift
/// QuoteSummary(
///     author: Text(verbatim: author.name),
///     colorSeed: author.id,
///     content: .available(kind: .photo, excerpt: Text(verbatim: caption), thumbnail: ImageReference(id: photoID))
/// )
/// ```
public struct QuoteSummary: Sendable, Equatable {
    /// What the quote shows of the item quoted.
    public enum Content: Sendable, Equatable {
        /// The item, as the device has it: its kind, a short part of its words, and a small picture of it.
        case available(kind: ContentKind, excerpt: Text? = nil, thumbnail: ImageReference? = nil)
        /// The item isn't on the device: the quote says so, and holds nothing of it.
        case unavailable
    }

    /// Who wrote the item quoted, such as their name, or "You".
    public var author: Text
    /// What picks the author's colour: the seed the app gives the author's ``Avatar``, so a person's name has the
    /// same colour in quotes, in a group's messages and on their avatar. The kit's logs never write it.
    public var colorSeed: String
    /// What the quote shows of the item.
    public var content: Content

    /// Creates a quote's summary.
    ///
    /// - Parameters:
    ///   - author: Who wrote the item quoted.
    ///   - colorSeed: What picks the author's colour, as for their avatar.
    ///   - content: What the quote shows of the item.
    public init(author: Text, colorSeed: String, content: Content) {
        self.author = author
        self.colorSeed = colorSeed
        self.content = content
    }
}
