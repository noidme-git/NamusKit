import NamusKitMessaging
import NamusKitUI

extension ContentKind {
    /// The kind of a NamusKitMessaging message, as a ``MessageRecord``'s is: ``deleted`` for one its author deleted,
    /// its first attachment's kind for one that carries files, and ``text`` for words alone.
    ///
    /// ```swift
    /// let kind = ContentKind(message)   // .photo
    /// ```
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - media: Where the app keeps the descriptions of attachments' media, or nil.
    public init(_ message: Message, media: (any MediaDirectory)? = nil) {
        let first = message.body.attachments.first.map { attachment in
            MessageRecord.Attachment(
                reference: attachment.reference,
                contentType: attachment.contentType,
                byteCount: attachment.byteCount,
                name: attachment.name
            )
        }
        self.init(isDeleted: message.isDeleted, firstAttachment: first, media: media)
    }
}
