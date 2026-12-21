import SwiftUI

/// Values that change how price labels look: the space between their parts, the tone of their discount, the role of
/// their caption, and the tone of a deal's price. ``PriceLabel`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the label is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductGrid()
///     .componentTokens(\.priceLabel, PriceLabelTokens(discountTone: .danger))
/// ```
///
/// The discount's and the deal's colours are tones, never colours, so the theme's checks cover them
/// (``Theme/verify(overrides:)``).
public struct PriceLabelTokens: Sendable, Hashable {
    /// The space between the price, the original price and the discount. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// The tone the discount badge is drawn in. Nil: success.
    public var discountTone: Tone?
    /// The role the caption under the price takes, such as "Incl. of all taxes". Nil: ``TextRole/caption``.
    public var captionRole: TextRole?
    /// The tone the price's amount is drawn in where the label shows a deal (``SwiftUI/View/priceTone(_:)``). Nil:
    /// the accent.
    public var dealTone: Tone?

    /// Creates price label tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the price, the original price and the discount.
    ///   - discountTone: The tone the discount badge is drawn in.
    ///   - captionRole: The role the caption takes.
    ///   - dealTone: The tone a deal's amount is drawn in.
    public init(
        spacing: CGFloat? = nil,
        discountTone: Tone? = nil,
        captionRole: TextRole? = nil,
        dealTone: Tone? = nil
    ) {
        self.spacing = spacing
        self.discountTone = discountTone
        self.captionRole = captionRole
        self.dealTone = dealTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PriceLabelTokens) -> PriceLabelTokens {
        PriceLabelTokens(
            spacing: overrides.spacing ?? spacing,
            discountTone: overrides.discountTone ?? discountTone,
            captionRole: overrides.captionRole ?? captionRole,
            dealTone: overrides.dealTone ?? dealTone
        )
    }
}
