import SwiftUI

/// Values that change how a grid of photos and videos sizes and spaces its tiles. ``MediaGrid`` draws with them; each
/// tile follows the media thumbnail's tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the grid is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// MediaScreen()
///     .componentTokens(\.mediaGrid, MediaGridTokens(tileMinimumSide: 120))
/// ```
public struct MediaGridTokens: Sendable, Hashable {
    /// The least side of a tile: the grid fits as many columns as tiles this wide allow, and at accessibility text
    /// sizes tiles twice as wide, so fewer. Never below the least tap area, ``HitArea/minimumSize``, as each tile is a
    /// tap target. Nil: 88 points, four columns across most phones.
    public var tileMinimumSide: CGFloat?
    /// The space between tiles, across and down. Nil: the theme's extra-extra-small space.
    public var spacing: CGFloat?

    /// Creates media grid tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tileMinimumSide: The least side of a tile.
    ///   - spacing: The space between tiles.
    public init(tileMinimumSide: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.tileMinimumSide = tileMinimumSide
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: MediaGridTokens) -> MediaGridTokens {
        MediaGridTokens(
            tileMinimumSide: overrides.tileMinimumSide ?? tileMinimumSide,
            spacing: overrides.spacing ?? spacing
        )
    }
}
