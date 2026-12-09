import Foundation
import NamusKitMedia
import NamusKitMessaging
import NamusKitUI

extension ContentKind {
    /// The kind of file an attachment is, for its icon and its word: from the description NamusKitMedia made of it
    /// when the app has one, or else from its content type.
    ///
    /// A description's kind decides: a photo is ``photo``, a video ``video(_:)`` and a voice note ``voice(_:)``, each
    /// with the length the description gives. Without one, or for a kind an app added, the content type decides:
    ///
    /// | Content type | Kind |
    /// |---|---|
    /// | `image/…`, but `image/svg+xml` | ``photo`` |
    /// | `video/…` | ``video(_:)``, with no length |
    /// | `audio/…` | ``audio``: only a description tells a voice note from a song |
    /// | `text/vcard`, `text/x-vcard`, `text/directory` | ``contact`` |
    /// | anything else, `image/svg+xml` included | ``document`` |
    ///
    /// Content types are read without regard to case or parameters, so `Image/JPEG; q=1` is a photo.
    ///
    /// - Parameters:
    ///   - attachment: The attachment.
    ///   - descriptor: The description of its media, or nil when the app has none.
    public init(_ attachment: Attachment, descriptor: MediaDescriptor? = nil) {
        switch descriptor?.kind {
        case .photo?:
            self = .photo
        case .video?:
            self = .video(descriptor?.duration)
        case .voiceNote?:
            self = .voice(descriptor?.duration)
        default:
            self.init(contentType: attachment.contentType)
        }
    }

    /// The kind of a whole message, as a quote or a list of conversations names it: ``deleted`` for one its author
    /// deleted, its first attachment's kind for one that carries files, and ``text`` for words alone.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - media: Where the app keeps the descriptions of attachments' media, or nil.
    public init(_ message: Message, media: (any MediaDirectory)? = nil) {
        if message.isDeleted {
            self = .deleted
        } else if let first = message.body.attachments.first {
            self.init(first, descriptor: media?.descriptor(for: first))
        } else {
            self = .text
        }
    }

    /// The kind a content type names, by its type and subtype alone.
    init(contentType: String) {
        let essence = contentType
            .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false)
            .first
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        let parts = essence.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, !parts[1].isEmpty else {
            self = .document
            return
        }
        switch (parts[0], parts[1]) {
        case ("image", "svg+xml"):
            // A drawing made of markup, not a picture an image decoder shows.
            self = .document
        case ("image", _):
            self = .photo
        case ("video", _):
            self = .video(nil)
        case ("audio", _):
            self = .audio
        case ("text", "vcard"), ("text", "x-vcard"), ("text", "directory"):
            self = .contact
        default:
            self = .document
        }
    }
}
