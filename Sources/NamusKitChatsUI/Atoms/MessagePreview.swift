import Foundation
import NamusKitMessaging
import NamusKitUI

/// What a row says about a message: what kind of item it is, for its icon and word, and a short part of its words.
///
/// The standard preview reads a NamusKitMessaging message by itself (see ``init(_:)``). An app whose messages carry
/// more, such as a poll or a shared place encoded in an attachment, gives an ``InboxModel`` its own:
///
/// ```swift
/// let inbox = InboxModel(store: store, files: files) { message in
///     if let poll = Poll(message) {
///         return MessagePreview(kind: .poll, excerpt: poll.question)
///     }
///     return MessagePreview(message)
/// }
/// ```
///
/// The row shows the excerpt on one line: the inbox joins its lines with spaces and cuts it short, and never reads it
/// as a key to localise.
public struct MessagePreview: Sendable, Equatable {
    /// What kind of item the message is.
    public var kind: ContentKind
    /// A short part of its words, or its caption; nil for none, when the kind's word says enough.
    public var excerpt: String?

    /// Creates a preview.
    ///
    /// - Parameters:
    ///   - kind: What kind of item the message is; words by default.
    ///   - excerpt: A short part of its words; none by default.
    public init(kind: ContentKind = .text, excerpt: String? = nil) {
        self.kind = kind
        self.excerpt = excerpt
    }

    /// The preview a message gives by itself: ``NamusKitUI/ContentKind/deleted`` once its author deleted it;
    /// otherwise the kind of its first attachment, by the attachment's content type, with the message's words as its
    /// caption; or else its words.
    ///
    /// | Content type | Kind | Excerpt without a caption |
    /// |---|---|---|
    /// | `image/*` | ``NamusKitUI/ContentKind/photo`` | none |
    /// | `video/*` | ``NamusKitUI/ContentKind/video(_:)`` | none |
    /// | `audio/*` without a file name | ``NamusKitUI/ContentKind/voice(_:)``: a clip recorded in the app | none |
    /// | `audio/*` with a file name | ``NamusKitUI/ContentKind/audio`` | the file's name |
    /// | `text/vcard`, `text/x-vcard`, `text/directory` | ``NamusKitUI/ContentKind/contact`` | the file's name |
    /// | anything else | ``NamusKitUI/ContentKind/document`` | the file's name |
    ///
    /// Lengths of clips aren't known from a message, so a video or a voice clip has none.
    public init(_ message: Message) {
        guard !message.isDeleted else {
            self.init(kind: .deleted)
            return
        }
        let words = message.body.text.contains(where: { !$0.isWhitespace }) ? message.body.text : nil
        guard let attachment = message.body.attachments.first else {
            self.init(kind: .text, excerpt: words)
            return
        }
        let name = attachment.name.flatMap { $0.contains(where: { !$0.isWhitespace }) ? $0 : nil }
        let type = Self.mediaType(of: attachment.contentType)
        switch type.top {
        case "image":
            self.init(kind: .photo, excerpt: words)
        case "video":
            self.init(kind: .video(nil), excerpt: words)
        case "audio":
            self.init(kind: name == nil ? .voice(nil) : .audio, excerpt: words ?? name)
        default:
            let isCard = type.top == "text" && Self.contactCardSubtypes.contains(type.sub)
            self.init(kind: isCard ? .contact : .document, excerpt: words ?? name)
        }
    }

    /// The subtypes of `text/` that hold a contact card.
    private static let contactCardSubtypes: Set<String> = ["vcard", "x-vcard", "directory"]

    /// A content type's top-level type and subtype, in lower case, without its parameters: `("image", "jpeg")` for
    /// `"Image/JPEG; q=1"`.
    private static func mediaType(of contentType: String) -> (top: String, sub: String) {
        let essence = contentType.split(separator: ";", maxSplits: 1).first ?? ""
        let parts = essence.split(separator: "/", maxSplits: 1).map {
            $0.trimmingCharacters(in: .whitespaces).lowercased()
        }
        return (parts.first ?? "", parts.count > 1 ? parts[1] : "")
    }
}
