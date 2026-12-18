import SwiftUI

/// Values that change how a list of offers spaces its parts. ``PromotionList`` draws with them; each offer's code
/// follows the copyable text's tokens, and its progress the threshold note's.
///
/// Every value is optional: nil keeps the theme's own, worked out where the list is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutScreen()
///     .componentTokens(\.promotionList, PromotionListTokens(padding: 12))
/// ```
public struct PromotionListTokens: Sendable, Hashable {
    /// The space around the header and the offers, inside the card. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between the header and each offer, either side of the separators. Nil: the theme's small space.
    public var rowSpacing: CGFloat?

    /// Creates promotion list tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space around the header and the offers.
    ///   - rowSpacing: The space between offers.
    public init(padding: CGFloat? = nil, rowSpacing: CGFloat? = nil) {
        self.padding = padding
        self.rowSpacing = rowSpacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PromotionListTokens) -> PromotionListTokens {
        PromotionListTokens(
            padding: overrides.padding ?? padding,
            rowSpacing: overrides.rowSpacing ?? rowSpacing
        )
    }
}
