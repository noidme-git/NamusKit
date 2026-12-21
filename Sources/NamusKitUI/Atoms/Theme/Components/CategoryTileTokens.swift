import SwiftUI

/// Values that change how a category tile is drawn: the space around its content, the space between its picture and
/// its title, and its picture's shape. ``CategoryTile`` draws with them; its card takes its look from the theme's card
/// surface and corners.
///
/// Every value is optional: nil keeps the theme's own, worked out where the tile is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// CategoriesPage()
///     .componentTokens(\.categoryTile, CategoryTileTokens(aspectRatio: 4.0 / 3.0))
/// ```
public struct CategoryTileTokens: Sendable, Hashable {
    /// The space between the card's edge and its picture and title, and between the picture's corner and its badge.
    /// Nil: the theme's small space.
    public var padding: CGFloat?
    /// The space between the picture and the title. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// The picture's width over its height. Nil: 1, a square.
    public var aspectRatio: CGFloat?

    /// Creates category tile tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space between the card's edge and its content, and inside the picture's corner around its
    ///     badge.
    ///   - spacing: The space between the picture and the title.
    ///   - aspectRatio: The picture's width over its height.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil, aspectRatio: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
        self.aspectRatio = aspectRatio
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CategoryTileTokens) -> CategoryTileTokens {
        CategoryTileTokens(
            padding: overrides.padding ?? padding,
            spacing: overrides.spacing ?? spacing,
            aspectRatio: overrides.aspectRatio ?? aspectRatio
        )
    }
}
