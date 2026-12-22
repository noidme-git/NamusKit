import SwiftUI

/// The count of the items there's no room to show, "+3", laid over the last picture shown: in its short form from a
/// thousand, "+6.4K", as ``CountText`` writes a compact count, in the look the view around gives, on the theme's
/// surface over media, in the shape of a loaded picture, so the picture shows dimmed under it.
///
/// One count of the rest wherever it covers a picture: an album's last tile, and a strip's last picture. The count
/// keeps to one line in the room it has, smaller where it must, never cut short. It takes no taps and says nothing
/// itself: the view under or around it does, as "3 more", every digit. It writes nothing to the log.
///
/// - Used by: ``MediaMosaic``'s last tile, and ``ThumbnailStrip``'s last picture where it counts more items than it
///   shows. ``ProductGallery``, ``ReviewRow``, ``MediaViewer`` and ``CaptureControls``' captures draw the same row of
///   pictures but never give it a count, so never show it.
struct OverflowCover: View {
    /// How many items there's no room for.
    let count: Int
    /// The count's look: a size that grows with the text where the picture does, or a fixed one where it doesn't.
    let look: TextLook

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let shape = LoadedImageLook.clipShape(theme.components.loadedImage, in: theme)
        OverflowCoverLook.words(count)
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

/// How the count over a picture is written, and how small it may get to stay on one line.
enum OverflowCoverLook {
    /// Half its size: enough for a count of thousands on a strip's smallest picture.
    static let minimumScale: CGFloat = 0.5

    /// "+21", or "+6.4K" from a thousand: the count with a plus sign, its number in the short form a compact count
    /// takes, as the language writes it.
    static func words(_ count: Int) -> Text {
        let number = Text(CountFormat.shown(count), format: CountFormat.style(for: .compact))
        return Text(
            "+\(number)",
            bundle: #bundle,
            comment: """
                The count over the last picture shown of the photos and videos past it, in its short form, such as \
                +21 or +6.4K: an album's last tile, or the last picture of a strip of a conversation's media.
                """
        )
    }
}
