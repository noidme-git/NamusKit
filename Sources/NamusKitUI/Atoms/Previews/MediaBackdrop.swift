import SwiftUI

/// A stand-in for a photo behind controls over media: a gradient of the palette's fills. For previews and the
/// gallery's samples of what sits over media, at any level.
///
/// ```swift
/// #Preview("Over media") {
///     ThemesPreview {
///         MediaBackdrop {
///             Icon(systemImage: "play.fill")
///         }
///     }
/// }
/// ```
struct MediaBackdrop<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(\.theme) private var theme

    var body: some View {
        content
            .padding(theme.spacing.large)
            .background(
                LinearGradient(
                    colors: [theme.palette.accent.fill, theme.palette.success.fill, theme.palette.warning.fill],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: SurfaceShape.roundedRectangle(radius: theme.corners.large)
            )
    }
}
