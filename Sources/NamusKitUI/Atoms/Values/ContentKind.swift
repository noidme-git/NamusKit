import SwiftUI

/// What kind of thing an item is, so a quote, a list row or a notification can show an icon and a word for it:
/// "Photo", "Voice message 0:42", "Location".
///
/// The app decides the kind. With NamusKitMedia, a `MediaKind` of `photo` is ``photo``, `video` is ``video(_:)`` and
/// `voiceNote` is ``voice(_:)``, with the clip's length when the app has it; a NamusKitMessaging `Message.Attachment`
/// gives its kind by its content type. Anything the kit has no word for is ``custom(systemImage:title:)``.
///
/// ```swift
/// let kind: ContentKind = .voice(.seconds(42))
/// let custom: ContentKind = .custom(systemImage: "gift", title: Text("Gift card"))
/// ```
public enum ContentKind: Sendable, Equatable {
    /// Words alone.
    case text
    /// A photo.
    case photo
    /// A video, with its length when the app knows it.
    case video(Duration?)
    /// A voice clip, with its length when the app knows it.
    case voice(Duration?)
    /// A sound file, such as a song.
    case audio
    /// A file, such as a PDF.
    case document
    /// A place, shared once.
    case location
    /// A place that follows the person for a while.
    case liveLocation
    /// Someone's contact card.
    case contact
    /// A poll.
    case poll
    /// A sticker.
    case sticker
    /// Something its author deleted.
    case deleted
    /// Anything else, with an SF Symbol and the app's word for it.
    case custom(systemImage: String, title: Text)
}
