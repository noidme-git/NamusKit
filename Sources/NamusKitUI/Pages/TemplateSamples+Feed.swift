import SwiftUI

/// The sample of the template whose pages people page through upwards, apart from the view's body so it stays short.
extension TemplateSampleView {
    /// A clip of a feed, as an app would pass it.
    struct FeedClip: Identifiable {
        let id: Int
        let caption: String
    }

    /// A feed of short videos on its first, its caption at its foot, muted, with its pause and mute.
    var pagedFeedSample: some View {
        PagedFeedTemplate(
            [
                FeedClip(id: 1, caption: "Shaping a bowl on the wheel, from one lump of clay"),
                FeedClip(id: 2, caption: "Glazing the bowls before the kiln")
            ],
            position: .constant(nil)
        ) { clip in
            Text(verbatim: clip.caption)
        } page: { _, _, _ in
            Rectangle()
                .fill(.tertiary)
        } overlay: { clip in
            Text(verbatim: clip.caption)
                .textStyle(.body)
        }
    }
}
