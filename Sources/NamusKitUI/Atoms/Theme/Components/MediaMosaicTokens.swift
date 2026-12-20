import SwiftUI

/// Values that change how an album of photos and videos spaces its tiles. ``MediaMosaic`` draws with them; each tile
/// follows the media thumbnail's tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the album is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.mediaMosaic, MediaMosaicTokens(spacing: 2))
/// ```
public struct MediaMosaicTokens: Sendable, Hashable {
    /// The space between an album's tiles. Nil: the theme's extra-extra-small space.
    public var spacing: CGFloat?

    /// Creates media mosaic tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between an album's tiles.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: MediaMosaicTokens) -> MediaMosaicTokens {
        MediaMosaicTokens(spacing: overrides.spacing ?? spacing)
    }
}
