import SwiftUI

/// Values that change how an offer's card spaces its parts: the caption, the amount, where the offer stands and the
/// answers. ``OfferCard`` draws with them; its amount follows the price's text role, and its answers the text button
/// style.
///
/// Every value is optional: nil keeps the theme's own, worked out where the card is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// ConversationScreen()
///     .componentTokens(\.offerCard, OfferCardTokens(spacing: 8))
/// ```
public struct OfferCardTokens: Sendable, Hashable {
    /// The space between the card's parts. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates offer card tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the card's parts.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: OfferCardTokens) -> OfferCardTokens {
        OfferCardTokens(spacing: overrides.spacing ?? spacing)
    }
}
