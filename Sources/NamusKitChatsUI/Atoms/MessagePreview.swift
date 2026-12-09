import Foundation
import NamusKitMessaging
import NamusKitUI

/// What a row says about a message: what kind of item it is, for its icon and word, and a short part of its words.
///
/// The standard preview reads a NamusKitMessaging message by itself (see ``init(_:)``). An app that knows more about
/// its messages gives an ``InboxModel`` its own, such as one that reads the voice notes and lengths NamusKitMedia
/// described, or polls encoded in an attachment:
///
/// ```swift
/// // descriptors: the NamusKitMedia descriptions the app keeps, by attachment reference.
/// let inbox = InboxModel(store: store, files: files) { message in
///     if let first = message.body.attachments.first,
///        let descriptor = descriptors[first.reference], descriptor.kind == .voiceNote {
///         return MessagePreview(kind: .voice(descriptor.duration))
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
    /// | `image/*`, but `image/svg+xml` | ``NamusKitUI/ContentKind/photo`` | none |
    /// | `video/*` | ``NamusKitUI/ContentKind/video(_:)`` | none |
    /// | `audio/*` without a file name | ``NamusKitUI/ContentKind/voice(_:)``: a clip recorded in an app | none |
    /// | `audio/*` with a file name | ``NamusKitUI/ContentKind/audio``: a sound file | the file's name |
    /// | `text/vcard`, `text/x-vcard`, `text/directory` | ``NamusKitUI/ContentKind/contact`` | the file's name |
    /// | anything else, `image/svg+xml` too | ``NamusKitUI/ContentKind/document`` | the file's name |
    ///
    /// Content types are read without regard to case or parameters, so `Image/JPEG; q=1` is a photo; one with no
    /// subtype, such as `image`, is a document. A file name of nothing but white space counts as none. A message
    /// doesn't say how long a clip is, so a video or a voice clip has no length here; an app whose media descriptions
    /// say so gives the model its own preview.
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
        case "image" where type.sub != "svg+xml":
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
    /// `"Image/JPEG; q=1"`; both empty when it names no subtype.
    private static func mediaType(of contentType: String) -> (top: String, sub: String) {
        let essence = contentType.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        let parts = essence.split(separator: "/", maxSplits: 1).map {
            $0.trimmingCharacters(in: .whitespaces).lowercased()
        }
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return ("", "") }
        return (parts[0], parts[1])
    }
}
