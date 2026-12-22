import NamusKitMedia
import NamusKitMessaging
import NamusKitUI

/// An attachment as a message's bubble shows it: what kind of file it is, its picture, shape and length, a voice
/// note's waveform, and its size and name.
///
/// It's made from a NamusKitMessaging `Message.Attachment` and, when the app has it, the `MediaDescriptor`
/// NamusKitMedia made of the file, which knows what the attachment alone doesn't: a voice note from a song, a photo's
/// shape before it loads, a clip's length and levels. Downloading, and the file's ``NamusKitUI/TransferState``, stay
/// with the app's transfer code, which finds the file by the attachment's reference.
///
/// ```swift
/// let item = AttachmentItem(attachment, descriptor: descriptions[attachment.reference])
/// ```
public struct AttachmentItem: Sendable, Equatable, Identifiable {
    /// The attachment, as the message carries it: the app opens and downloads the file by its reference.
    public var attachment: Message.Attachment
    /// What kind of file it is, with a video's or a voice note's length when its description gives one.
    public var kind: ContentKind
    /// The picture a photo or a video shows, for the app's image loader, which loads it by the attachment's
    /// reference; nil for other kinds.
    public var image: ImageReference?
    /// A tiny copy of a photo or a video's first frame, for the app to show blurred while the file arrives; nil when
    /// the description has none.
    public var placeholder: Placeholder?
    /// The picture's width over its height, so the bubble keeps the room it needs before the picture loads; nil when
    /// it isn't known.
    public var aspectRatio: Double?
    /// A voice note's levels from 0 to 1, in order, for its waveform; empty when they aren't known.
    public var waveform: [Float]
    /// The file's size in bytes: the attachment's, or else what its description says was sent; nil when neither
    /// knows.
    public var byteCount: Int?

    /// The attachment's identifier among a message's: its reference. The kit's logs never write it, since a reference
    /// can be an address.
    public var id: String {
        attachment.reference
    }

    /// The file's name to show, as the sender gave it, or nil. The kit's logs never write it.
    public var fileName: String? {
        attachment.name
    }

    /// The attachment as a bubble shows it.
    ///
    /// - Parameters:
    ///   - attachment: The attachment.
    ///   - descriptor: The description NamusKitMedia made of its media, or nil when the app has none.
    public init(_ attachment: Message.Attachment, descriptor: MediaDescriptor? = nil) {
        self.attachment = attachment
        kind = ContentKind(attachment, descriptor: descriptor)
        switch kind {
        case .photo, .video:
            image = ImageReference(id: attachment.reference)
            placeholder = descriptor?.placeholder
            aspectRatio = (descriptor?.pixelSize ?? descriptor?.placeholder?.pixelSize).map(\.aspectRatio)
        default:
            image = nil
            placeholder = nil
            aspectRatio = nil
        }
        waveform = descriptor?.waveform?.levels ?? []
        byteCount = attachment.byteCount ?? descriptor?.byteCount
    }
}
