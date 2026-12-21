import SwiftUI

/// A video's length over its picture, with a video symbol before it, on the theme's surface over media, in the small
/// controls' corners: so a video's picture says it's a video, and how long, at a glance. VoiceOver hears the length in
/// the words of the view the picture is in instead, and the mark itself is skipped. It writes nothing to the log.
///
/// - Used by: ``MediaThumbnail``, beside the time, and ``PhotoSlotGrid``, at a video's bottom leading corner.
struct VideoLengthMark: View {
    /// The video's length.
    let length: Duration

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xxSmall) {
            Icon(systemImage: "video.fill", coloring: .inherited)
            DurationText(length)
        }
        .textLook(TextLook(.caption, coloring: .inherited))
        .padding(.horizontal, theme.spacing.xSmall)
        .padding(.vertical, theme.spacing.xxSmall)
        .surface(.overlayOnMedia, in: theme.corners.smallControl)
        .viewAccessibility(.hidden)
    }
}
