import Foundation
import NamusKitMedia
import NamusKitUI

extension ContentKind {
    /// The kind of file an attachment is, for its icon and its word: from its content type and file name, or from
    /// the description NamusKitMedia made of it when the app has one that agrees with its content type.
    ///
    /// Without a description, the content type and the file name decide:
    ///
    /// | Content type | Kind |
    /// |---|---|
    /// | `image/…`, but `image/svg+xml` | ``photo`` |
    /// | `video/…` | ``video(_:)``, with no length |
    /// | `audio/…` without a file name | ``voice(_:)``, with no length: a clip recorded in an app |
    /// | `audio/…` with a file name | ``audio``: a sound file, such as a song |
    /// | `text/vcard`, `text/x-vcard`, `text/directory` | ``contact`` |
    /// | anything else, `image/svg+xml` included | ``document`` |
    ///
    /// A description adds what the attachment alone doesn't say: a photo is ``photo``, a video ``video(_:)`` and a
    /// voice note ``voice(_:)``, each with the length the description gives. Since the sender writes both, a
    /// description decides only when the content type agrees with it: an image other than `image/svg+xml` for a
    /// photo, a video for a video, and audio for a voice note. Otherwise, and for a kind an app added, the table
    /// decides, so a file that isn't a picture never reaches an image loader as one.
    ///
    /// Content types are read without regard to case or parameters, so `Image/JPEG; q=1` is a photo. One with no
    /// subtype, such as `image`, or with white space inside its type or subtype, such as `image /jpeg`, isn't well
    /// formed, and is a ``document``. A file name of nothing but white space counts as none.
    ///
    /// - Parameters:
    ///   - attachment: The attachment.
    ///   - descriptor: The description of its media, or nil when the app has none.
    public init(_ attachment: MessageRecord.Attachment, descriptor: MediaDescriptor? = nil) {
        let type = MediaType(attachment.contentType)
        switch descriptor?.kind {
        case .photo? where type.isPicture:
            self = .photo
        case .video? where type.top == "video":
            self = .video(descriptor?.duration)
        case .voiceNote? where type.top == "audio":
            self = .voice(descriptor?.duration)
        default:
            let hasFileName = attachment.name?.contains { !$0.isWhitespace } ?? false
            self.init(type, hasFileName: hasFileName)
        }
    }

    /// The kind of a whole message, as a quote or a list of conversations names it: ``deleted`` for one its author
    /// deleted, its first attachment's kind for one that carries files, and ``text`` for words alone.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - media: Where the app keeps the descriptions of attachments' media, or nil.
    public init(_ message: MessageRecord, media: (any MediaDirectory)? = nil) {
        self.init(isDeleted: message.isDeleted, firstAttachment: message.body.attachments.first, media: media)
    }

    /// The kind of a message that's deleted or not, and carries `first` as its first attachment, or none.
    init(isDeleted: Bool, firstAttachment first: MessageRecord.Attachment?, media: (any MediaDirectory)?) {
        if isDeleted {
            self = .deleted
        } else if let first {
            self.init(first, descriptor: media?.descriptor(for: first))
        } else {
            self = .text
        }
    }

    /// The kind the table gives a content type, and whether the file has a name.
    private init(_ type: MediaType, hasFileName: Bool) {
        guard !type.isPicture else {
            self = .photo
            return
        }
        switch type.top {
        case "video":
            self = .video(nil)
        case "audio":
            self = hasFileName ? .audio : .voice(nil)
        case "text" where MediaType.contactCardSubtypes.contains(type.sub):
            self = .contact
        default:
            self = .document
        }
    }
}

/// A content type's type and subtype, in lower case, without its parameters: ("image", "jpeg") for
/// `Image/JPEG; q=1`; both empty when it isn't well formed: no subtype, or white space inside the type or subtype.
private struct MediaType {
    /// The top-level type, such as "image".
    var top: String
    /// The subtype, such as "jpeg".
    var sub: String

    /// The subtypes of `text/` that hold a contact card.
    static let contactCardSubtypes: Set<String> = ["vcard", "x-vcard", "directory"]

    init(_ contentType: String) {
        let essence = contentType
            .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        let parts = essence.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && !$0.contains(where: \.isWhitespace) }) else {
            top = ""
            sub = ""
            return
        }
        top = parts[0]
        sub = parts[1]
    }

    /// Whether it's a picture an image decoder shows: an image, but not a drawing made of markup.
    var isPicture: Bool {
        top == "image" && sub != "svg+xml"
    }
}
