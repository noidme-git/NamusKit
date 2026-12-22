import NamusKitMedia
import NamusKitMessaging

/// What the app knows about the media a message carries: the description NamusKitMedia made of it, which tells its
/// kind, shape, length and waveform before its bytes arrive.
///
/// A NamusKitMessaging `Message.Attachment` holds only a reference, a content type, a size and a name, so a voice
/// note and a song look alike and a photo has no shape until it loads. An app that keeps each attachment's
/// `MediaDescriptor`, such as one sent beside the message, hands them over through a directory, and bubbles show voice
/// notes with their waveforms and keep each photo's room before it loads.
///
/// A directory is asked on the main actor for every attachment the screen shows, so make it a snapshot the app keeps
/// current, and give the ``ConversationModel`` a new one when a description arrives.
///
/// ```swift
/// struct Descriptions: MediaDirectory {
///     var byReference: [String: MediaDescriptor]
///
///     func descriptor(for attachment: Message.Attachment) -> MediaDescriptor? {
///         byReference[attachment.reference]
///     }
/// }
/// ```
public protocol MediaDirectory: Sendable {
    /// The description of the media `attachment` refers to, or nil when the app has none.
    func descriptor(for attachment: Message.Attachment) -> MediaDescriptor?
}
