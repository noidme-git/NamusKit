import SwiftUI

/// The count of the items there's no room to show, "+3", laid over the last picture shown: the kit's words for the
/// count, in the look the view around gives, on the theme's surface over media, in the shape of a loaded picture, so
/// the picture shows dimmed under it.
///
/// One count of the rest wherever it covers a picture: an album's last tile, and a strip's last picture. The count
/// keeps to one line in the room it has, smaller where it must, never cut short. It takes no taps and says nothing
/// itself: the view under or around it does, as "3 more". It writes nothing to the log.
///
/// - Used by: ``MediaMosaic``'s last tile, and the last picture of the row of pictures ``ThumbnailStrip``,
///   ``ProductGallery``, ``ReviewRow`` and ``MediaViewer`` draw, where the strip counts more items than it shows.
struct OverflowCover: View {
    /// How many items there's no room for.
    let count: Int
    /// The count's look: a size that grows with the text where the picture does, or a fixed one where it doesn't.
    let look: TextLook

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shape = LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)
        Text(KitWords.overflow(count))
            .textLook(look)
            .lineLimit(1)
            .minimumScaleFactor(OverflowCoverLook.minimumScale)
            .padding(theme.spacing.xxSmall)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The count sits on the picture: where the theme raises its surface, the shadow ends at the picture's edge.
            .surface(.overlayOnMedia, in: shape)
            .clipShape(shape)
            .allowsHitTesting(false)
    }
}

/// How small the count over a picture may get to stay on one line.
enum OverflowCoverLook {
    /// Half its size: enough for a count of thousands on a strip's smallest picture.
    static let minimumScale: CGFloat = 0.5
}
