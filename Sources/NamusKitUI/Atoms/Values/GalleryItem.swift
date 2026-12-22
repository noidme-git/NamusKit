import SwiftUI

/// One picture among several a person looks through: a photo, a video, an item to turn round, or a model to see in a
/// room; a product's or a listing's pictures, a review's photos.
///
/// The app makes one for each picture it shows, with an identifier that outlives the item's place among the others.
/// `image` is what its tile shows: the photo, the frame the app shows for a video, a turntable's first frame or a
/// picture of a model. The kit never plays a video, the app does when it's asked; a turntable turns in the kit's
/// ``Turntable``, from the app's frames; and the app opens a model in its own viewer, such as AR Quick Look, when it's
/// asked. A nil `image` is a picture the person may not see yet, which shows a lock, as ``LoadedImage`` shows one: a
/// hidden item is never asked to play, turn or open, and opens full screen with its lock, as a hidden photo does.
///
/// ```swift
/// let items = listing.media.map { media in
///     GalleryItem(id: media.id, image: media.reference, kind: media.isVideo ? .video(length: media.length) : .photo)
/// } + [
///     GalleryItem(
///         id: "spin",
///         image: listing.turntable.first,
///         kind: .turntable(frames: listing.turntable, label: Text("360-degree view"))
///     )
/// ]
/// ProductGallery(items, selection: $page)
/// ```
///
/// Pure value code: it writes nothing to the log. The views that show it write its position and its kind, never its
/// identifier in the clear, what it shows or the app's words.
public struct GalleryItem: Sendable, Hashable, Identifiable {
    /// What a picture is of: a photo, a video with its length, an item to turn round, or a model to see in a room.
    ///
    /// Two kinds are equal when their values and the app's words are. A kind hashes without the app's words, since
    /// `Text` can't be hashed, as ``ImageReference`` hashes without its label.
    public enum Kind: Sendable, Hashable {
        /// A photo.
        case photo
        /// A video, with its length where the app has it.
        case video(length: Duration?)
        /// An item a person turns round by dragging, through the app's photos of it taken a few degrees apart all the
        /// way round, in order; a ``Turntable`` turns through 36 at most, as it keeps each decoded. `label` names it
        /// for VoiceOver, on its tile and as it turns, such as "360-degree view".
        case turntable(frames: [ImageReference], label: Text)
        /// A 3D model of the item, which the app opens in its own viewer, such as AR Quick Look, to place it in the
        /// person's room. `label` names it for VoiceOver, such as "View in your room". Leave it out where the device
        /// can't show one.
        case model(label: Text)

        /// Hashes the kind and its values, without the app's words: equal kinds hash alike.
        public func hash(into hasher: inout Hasher) {
            switch self {
            case .photo:
                hasher.combine(0)
            case .video(let length):
                hasher.combine(1)
                hasher.combine(length)
            case .turntable(let frames, _):
                hasher.combine(2)
                hasher.combine(frames)
            case .model:
                hasher.combine(3)
            }
        }
    }

    /// What the app finds the item by. The kit's logs write it only redacted.
    public var id: String
    /// What its tile shows: the photo, a video's frame, a turntable's first frame or a picture of a model; nil for one
    /// the person may not see yet.
    public var image: ImageReference?
    /// A small image the app made of it, shown scaled up and blurred until the picture is there; nil for none.
    public var preview: ImageReference?
    /// Whether it's a photo, a video, a turntable or a model.
    public var kind: Kind

    /// Creates an item.
    ///
    /// - Parameters:
    ///   - id: What the app finds the item by.
    ///   - image: What its tile shows, to load; nil for one the person may not see yet.
    ///   - preview: A small image shown blurred until the picture is there; none by default.
    ///   - kind: A photo, the default, a video with its length, a turntable or a model.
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
        /// Asks the app to open the model.
        case openModel
        /// Shows the pictures full screen, from this one.
        case showFullScreen
    }

    /// What opening it does, wherever a person opens it, a gallery's page or a review's photo: a video plays where the
    /// app can play it (`canPlayVideo`), and a model opens where the app can open one (`canOpenModel`); a photo, a
    /// turntable, which turns full screen, or a video or a model the app doesn't open, shows full screen, the video as
    /// its frame and the model as its picture; and an item the person may not see yet, whose `image` is nil, shows
    /// full screen as a hidden photo does, with its lock, never playing or opening.
    func opening(canPlayVideo: Bool, canOpenModel: Bool) -> Opening {
        guard image != nil else { return .showFullScreen }
        switch kind {
        case .video where canPlayVideo: return .playVideo
        case .model where canOpenModel: return .openModel
        case .photo, .video, .turntable, .model: return .showFullScreen
        }
    }
}

extension GalleryItem.Kind {
    /// The mark a turntable's picture carries, and a turntable carries in its corner as it turns: the 360° symbol.
    static let turntableSymbol = "rotate.3d"

    /// What VoiceOver calls it: the kit's "Photo" or "Video", or the app's words for a turntable or a model.
    var name: ViewAccessibility.Words {
        switch self {
        case .photo: .kit(ContentKind.photoWords)
        case .video: .kit(ContentKind.videoWords)
        case .turntable(_, let label), .model(let label): .given(label)
        }
    }

    /// What it's called where it's drawn in words, as a view-once item's: the same words as ``name``.
    var title: Text {
        switch self {
        case .photo: Text(ContentKind.photoWords)
        case .video: Text(ContentKind.videoWords)
        case .turntable(_, let label), .model(let label): label
        }
    }

    /// The symbol its picture carries, so a person sees what a tap does: a video's play mark, a turntable's 360°
    /// symbol, a model's AR symbol; nil for a photo.
    var markSymbol: String? {
        switch self {
        case .photo: nil
        case .video: "play.fill"
        case .turntable: Self.turntableSymbol
        case .model: "arkit"
        }
    }

    /// Its name in the log.
    var logName: String {
        switch self {
        case .photo: "photo"
        case .video: "video"
        case .turntable: "turntable"
        case .model: "model"
        }
    }

    /// Whether it's a video.
    var isVideo: Bool {
        if case .video = self { true } else { false }
    }

    /// A video's length in words, as VoiceOver reads it, "1 minute, 2 seconds"; nil for any other kind, or a video
    /// whose length the app doesn't have.
    var spokenLength: Text? {
        if case .video(let length?) = self {
            Text(length, format: DurationFormat.spokenStyle)
        } else {
            nil
        }
    }
}
