import SwiftUI

/// Values that change how a profile's tiles look: the space around their words, between the name and its marks, and
/// the photo's shape. ``ProfileTile`` draws with them; its surface and corners are the theme's card's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the tile is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// LikesGrid()
///     .componentTokens(\.profileTile, ProfileTileTokens(photoAspectRatio: 1))
/// ```
public struct ProfileTileTokens: Sendable, Hashable {
    /// The space around the words over the photo and under it. Nil: the theme's small space.
    public var padding: CGFloat?
    /// The space between the name and the marks beside it, and between the lines under the photo. Nil: the theme's
    /// smallest space.
    public var spacing: CGFloat?
    /// The photo's width over its height, such as 1 for a square. Nil, or a ratio that isn't above zero: three wide
    /// to four high.
    public var photoAspectRatio: CGFloat?

    /// Creates profile tile tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space around the words over the photo and under it.
    ///   - spacing: The space between the name and the marks beside it, and between the lines under the photo.
    ///   - photoAspectRatio: The photo's width over its height.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil, photoAspectRatio: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
        self.photoAspectRatio = photoAspectRatio
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ProfileTileTokens) -> ProfileTileTokens {
        ProfileTileTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            photoAspectRatio: overrides.photoAspectRatio ?? photoAspectRatio
        )
    }
}
