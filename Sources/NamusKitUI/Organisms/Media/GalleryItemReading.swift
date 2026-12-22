import SwiftUI

/// What VoiceOver reads of a picture a person opens, wherever the kit draws it: its kind as its name, "Photo" or
/// "Video", or the app's words for a turntable or a model, "360-degree view", then its picture's own label, why the
/// picture doesn't show yet, and a video's length in words, as "Video, A beach, 1 minute, 2 seconds". A picture the
/// person may not see yet reads "Hidden" in place of its label, and one that failed to load reads "Couldn't load",
/// with "Try Again" among its actions.
///
/// The one rule for a photo's or a video's reading: a ``MediaThumbnail`` in a conversation or on a gallery's page, and
/// the small pictures of a gallery's or a review's strip, read their item alike; the strip adds the picture's place.
/// The kind comes first, so every item says what it is, and the app's description of the picture follows it.
///
/// Pure value code: it writes nothing to the log.
struct GalleryItemReading: Equatable {
    /// Whether it's a photo, a video, a turntable or a model.
    let kind: GalleryItem.Kind
    /// Its picture, as the picture reads itself.
    let picture: LoadedImageReading

    /// The reading of an item of `kind`, whose picture reads as `picture`.
    init(kind: GalleryItem.Kind, picture: LoadedImageReading) {
        self.kind = kind
        self.picture = picture
    }

    /// The reading of `item`, whose picture's load is at `stage`, with or without a loader to load it with.
    init(_ item: GalleryItem, stage: LoadedImageStage, hasLoader: Bool) {
        self.init(kind: item.kind, picture: LoadedImageReading(stage, of: item.image, hasLoader: hasLoader))
    }

    /// Its name: its kind, "Photo" or "Video", or the app's words for a turntable or a model.
    var label: ViewAccessibility.Words {
        kind.name
    }

    /// What follows its name: the picture's label and why it doesn't show yet, then a video's length in words.
    var words: [Text] {
        picture.words + [kind.spokenLength].compactMap(\.self)
    }

    /// Its actions by name: "Try Again", which runs `retry`, the control's own action that loads the picture again,
    /// once its load failed; none otherwise.
    func actions(retry: some Hashable & Sendable) -> [ViewAccessibility.NamedAction] {
        picture.actions(retry: retry)
    }
}
