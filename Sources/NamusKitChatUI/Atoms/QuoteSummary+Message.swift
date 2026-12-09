import Foundation
import NamusKitMessaging
import NamusKitUI
import SwiftUI

extension QuoteSummary {
    /// The quote of a message, above a reply to it or in the composer: who wrote it, its kind, a short part of its
    /// words, and a small picture of a photo or a video.
    ///
    /// A message its author deleted is still quoted, as ``ContentKind/deleted`` with no words. The words are the
    /// message's own, with runs of spaces and line breaks made one space and cut to ``maximumExcerptLength``
    /// characters, so a long message quotes as its start. A photo's or video's caption is its excerpt, and the
    /// attachment's reference is its thumbnail's, for the app's image loader.
    ///
    /// ```swift
    /// let quote = QuoteSummary(original, author: people.author(of: original))
    /// ```
    ///
    /// - Parameters:
    ///   - message: The message quoted.
    ///   - author: Who wrote it, as the app shows them.
    ///   - media: Where the app keeps the descriptions of attachments' media, or nil.
    public init(_ message: Message, author: AuthorSummary, media: (any MediaDirectory)? = nil) {
        let kind = ContentKind(message, media: media)
        var thumbnail: ImageReference?
        if !message.isDeleted, let first = message.body.attachments.first {
            switch kind {
            case .photo, .video:
                thumbnail = ImageReference(id: first.reference)
            default:
                break
            }
        }
        let excerpt = message.isDeleted ? nil : Self.excerpt(of: message.body.text)
        self.init(
            author: Text(verbatim: author.name),
            colorSeed: author.colorSeed,
            content: .available(kind: kind, excerpt: excerpt.map { Text(verbatim: $0) }, thumbnail: thumbnail)
        )
    }

    /// The most characters of a message's words a quote keeps, before "…".
    public static let maximumExcerptLength = 200

    /// The quote of a message that isn't on this device: it says so, and holds nothing of it, its author included.
    static let unavailable = QuoteSummary(author: Text(verbatim: ""), colorSeed: "", content: .unavailable)

    /// `text` as a quote shows it: runs of white space, line breaks included, made one space, the ends trimmed, and
    /// cut to ``maximumExcerptLength`` characters with "…"; nil when nothing is left.
    static func excerpt(of text: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return nil }
        guard words.count > maximumExcerptLength else { return words }
        var cut = words.prefix(maximumExcerptLength)
        if cut.last == " " {
            cut = cut.dropLast()
        }
        return String(cut) + "…"
    }
}
