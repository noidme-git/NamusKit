import NamusKitMedia
import NamusKitUI

extension ContentKind {
    /// The kind of an item, for its icon and its word: a photo is ``photo``, a video ``video(_:)`` and a voice note
    /// ``voice(_:)``, each with the item's length when it's known; nil for a kind an app added, which the app names
    /// itself.
    ///
    /// - Parameter item: The item.
    public init?(_ item: MediaItem) {
        switch item.kind {
        case .photo:
            self = .photo
        case .video:
            self = .video(item.duration)
        case .voiceNote:
            self = .voice(item.duration)
        default:
            return nil
        }
    }
}
