import SwiftUI

/// Values that change how thumbnails of photos and videos place their marks: the space between the picture's edges
/// and the marks on it, such as a video's length and the time. ``MediaThumbnail`` draws with them; the picture takes
/// its clipping from ``LoadedImageTokens``, and the transfer control its look from ``TransferOverlayTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the thumbnail is drawn. Lengths are in points
/// at the regular density, before the theme's density scales them.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.mediaThumbnail, MediaThumbnailTokens(padding: 4))
/// ```
public struct MediaThumbnailTokens: Sendable, Hashable {
    /// The space between the picture's edges and the marks on it. Nil: the theme's extra-small space.
    public var padding: CGFloat?

    /// Creates media thumbnail tokens; a value left out keeps the theme's.
    ///
    /// - Parameter padding: The space between the picture's edges and the marks on it.
    public init(padding: CGFloat? = nil) {
        self.padding = padding
    }

    /// The space between the picture's edges and its marks in `theme`.
    func padding(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(padding, in: theme, standard: theme.spacing.xSmall)
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: MediaThumbnailTokens) -> MediaThumbnailTokens {
        MediaThumbnailTokens(padding: overrides.padding ?? padding)
    }
}
