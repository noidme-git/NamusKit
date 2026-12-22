import SwiftUI

/// Values that change how a media viewer's bars look: the padding inside them and the space between their parts.
/// ``MediaViewer`` draws with them, and ``StoryViewer``'s bars too; its pages follow ``CarouselTokens`` and its photos
/// ``ZoomableImageTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the viewer is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// PhotoViewerScreen()
///     .componentTokens(\.mediaViewer, MediaViewerTokens(padding: 12))
/// ```
public struct MediaViewerTokens: Sendable, Hashable {
    /// The padding inside the viewer's bars. Nil: the theme's small space.
    public var padding: CGFloat?
    /// The space between the parts of a bar, such as the caption and the actions. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates media viewer tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The padding inside the viewer's bars.
    ///   - spacing: The space between the parts of a bar.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: MediaViewerTokens) -> MediaViewerTokens {
        MediaViewerTokens(padding: overrides.padding ?? padding, spacing: overrides.spacing ?? spacing)
    }
}
