import SwiftUI

/// Values that change how a cart's row lays out: its photo's side, the space between its lines and the padding around
/// them. ``CartRow`` draws with them; its price, its stepper and its buttons take their look from their own tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// CartScreen()
///     .componentTokens(\.cartRow, CartRowTokens(imageSide: 80))
/// ```
public struct CartRowTokens: Sendable, Hashable {
    /// The side of the row's square photo. Nil: the diameter of the theme's large rings.
    public var imageSide: CGFloat?
    /// The space between the row's lines. Nil: the theme's extra small space.
    public var spacing: CGFloat?
    /// The padding around the row's photo and words. Nil: the theme's small space.
    public var padding: CGFloat?

    /// Creates cart row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - imageSide: The side of the row's square photo.
    ///   - spacing: The space between the row's lines.
    ///   - padding: The padding around the row's photo and words.
    public init(imageSide: CGFloat? = nil, spacing: CGFloat? = nil, padding: CGFloat? = nil) {
        self.imageSide = imageSide
        self.spacing = spacing
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CartRowTokens) -> CartRowTokens {
        CartRowTokens(
            imageSide: overrides.imageSide ?? imageSide,
            spacing: overrides.spacing ?? spacing,
            padding: overrides.padding ?? padding
        )
    }
}
