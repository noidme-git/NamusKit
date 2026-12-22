import SwiftUI

/// Values that change how a product card lays out: the space between its words, the padding around them, the shape of
/// its photo and a list card's photo's side, how many of the product's colours it shows, and the tone of its save
/// toggle. ``ProductCard`` draws with them, in each of its styles, and a ``DealCard`` takes its photo's shape from
/// them; their price, rating and marks take their look from their own tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductGrid()
///     .componentTokens(\.productCard, ProductCardTokens(imageAspectRatio: 0.75, saveTone: .danger))
/// ```
public struct ProductCardTokens: Sendable, Hashable {
    /// The space between the card's lines of words. Nil: the theme's extra small space.
    public var spacing: CGFloat?
    /// The padding around the card's words. Nil: the theme's small space.
    public var padding: CGFloat?
    /// The photo's width over its height, in the grid and compact styles and on a deal's card; a list card's photo is
    /// square. Nil, or a value that isn't above zero: 1, a square.
    public var imageAspectRatio: CGFloat?
    /// The side of a list card's square photo. Nil: the diameter of the theme's extra large rings.
    public var listImageSide: CGFloat?
    /// How many of the product's colours show before the rest are counted; none below zero. Nil: 4.
    public var maximumSwatches: Int?
    /// The tone of the save toggle's symbol while the product is saved. Nil: the accent.
    public var saveTone: Tone?

    /// Creates product card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the card's lines of words.
    ///   - padding: The padding around the card's words.
    ///   - imageAspectRatio: The photo's width over its height, in the grid and compact styles.
    ///   - listImageSide: The side of a list card's square photo.
    ///   - maximumSwatches: How many of the product's colours show before the rest are counted.
    ///   - saveTone: The tone of the save toggle's symbol while the product is saved.
    public init(
        spacing: CGFloat? = nil,
        padding: CGFloat? = nil,
        imageAspectRatio: CGFloat? = nil,
        listImageSide: CGFloat? = nil,
        maximumSwatches: Int? = nil,
        saveTone: Tone? = nil
    ) {
        self.spacing = spacing
        self.padding = padding
        self.imageAspectRatio = imageAspectRatio
        self.listImageSide = listImageSide
        self.maximumSwatches = maximumSwatches
        self.saveTone = saveTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ProductCardTokens) -> ProductCardTokens {
        ProductCardTokens(
            spacing: overrides.spacing ?? spacing,
            padding: overrides.padding ?? padding,
            imageAspectRatio: overrides.imageAspectRatio ?? imageAspectRatio,
            listImageSide: overrides.listImageSide ?? listImageSide,
            maximumSwatches: overrides.maximumSwatches ?? maximumSwatches,
            saveTone: overrides.saveTone ?? saveTone
        )
    }
}
