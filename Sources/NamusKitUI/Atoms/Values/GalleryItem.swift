import SwiftUI

/// One photo or video among several a person looks through: a product's or a listing's pictures, a review's photos.
///
/// The app makes one for each picture it shows, with an identifier that outlives the item's place among the others.
/// A video's `image` is the frame the app shows for it; the kit never plays a video, the app does when it's asked. A
/// nil `image` is a picture the person may not see yet, which shows a lock, as ``LoadedImage`` shows one: a hidden
/// video is never asked to play, and opens full screen with its lock, as a hidden photo does.
///
/// ```swift
/// let items = listing.media.map { media in
///     GalleryItem(id: media.id, image: media.reference, kind: media.isVideo ? .video(length: media.length) : .photo)
/// }
/// ProductGallery(items, selection: $page)
/// ```
///
/// Pure value code: it writes nothing to the log. The views that show it write its position, never its identifier in
/// the clear or what it shows.
public struct GalleryItem: Sendable, Hashable, Identifiable {
    /// What a picture is of: a photo, or a video with its length.
    public enum Kind: Sendable, Hashable {
        /// A photo.
        case photo
        /// A video, with its length where the app has it.
        case video(length: Duration?)
    }

    /// What the app finds the item by. The kit's logs write it only redacted.
    public var id: String
    /// The picture: the photo, or the frame a video shows; nil for one the person may not see yet.
    public var image: ImageReference?
    /// A small image the app made of it, shown scaled up and blurred until the picture is there; nil for none.
    public var preview: ImageReference?
    /// Whether it's a photo or a video.
    public var kind: Kind

    /// Creates an item.
    ///
    /// - Parameters:
    ///   - id: What the app finds the item by.
    ///   - image: The picture to load; nil for one the person may not see yet.
    ///   - preview: A small image shown blurred until the picture is there; none by default.
    ///   - kind: A photo, the default, or a video with its length.
    public init(id: String, image: ImageReference?, preview: ImageReference? = nil, kind: Kind = .photo) {
        self.id = id
        self.image = image
        self.preview = preview
        self.kind = kind
    }
}

extension GalleryItem {
    /// What opening an item does.
    enum Opening: Equatable {
        /// Asks the app to play the video.
        case playVideo
        /// Shows the pictures full screen, from this one.
        case showFullScreen
    }

    /// What opening it does, wherever a person opens it, a gallery's page or a review's photo: a video plays where the
    /// app can play it (`canPlayVideo`); a photo, or a video the app doesn't play, shows full screen, the video as its
    /// frame; and a video the person may not see yet, whose `image` is nil, shows full screen as a hidden photo does,
    /// with its lock, never playing.
    func opening(canPlayVideo: Bool) -> Opening {
        kind.isVideo && canPlayVideo && image != nil ? .playVideo : .showFullScreen
    }
}

extension GalleryItem.Kind {
    /// Its kit word, "Photo" or "Video".
    var words: LocalizedStringResource {
        switch self {
        case .photo: ContentKind.photoWords
        case .video: ContentKind.videoWords
        }
    }

    /// Its name in the log.
    var logName: String {
        switch self {
        case .photo: "photo"
        case .video: "video"
        }
    }

    /// Whether it's a video.
    var isVideo: Bool {
        if case .video = self { true } else { false }
    }

    /// A video's length in words, as VoiceOver reads it, "1 minute, 2 seconds"; nil for a photo, or a video whose
    /// length the app doesn't have.
    var spokenLength: Text? {
        if case .video(let length?) = self {
            Text(length, format: DurationFormat.spokenStyle)
        } else {
            nil
        }
    }
}
