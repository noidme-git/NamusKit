import SwiftUI

/// Values that change how price labels look: the space between their parts, the tone of their discount, and the role
/// of their caption. ``PriceLabel`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the label is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductGrid()
///     .componentTokens(\.priceLabel, PriceLabelTokens(discountTone: .danger))
/// ```
///
/// The discount's colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``).
public struct PriceLabelTokens: Sendable, Hashable {
    /// The space between the price, the original price and the discount. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// The tone the discount badge is drawn in. Nil: success.
    public var discountTone: Tone?
    /// The role the caption under the price takes, such as "Incl. of all taxes". Nil: ``TextRole/caption``.
    public var captionRole: TextRole?

    /// Creates price label tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the price, the original price and the discount.
    ///   - discountTone: The tone the discount badge is drawn in.
    ///   - captionRole: The role the caption takes.
    public init(spacing: CGFloat? = nil, discountTone: Tone? = nil, captionRole: TextRole? = nil) {
        self.spacing = spacing
        self.discountTone = discountTone
        self.captionRole = captionRole
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PriceLabelTokens) -> PriceLabelTokens {
        PriceLabelTokens(
            spacing: overrides.spacing ?? spacing,
            discountTone: overrides.discountTone ?? discountTone,
            captionRole: overrides.captionRole ?? captionRole
        )
    }
}
