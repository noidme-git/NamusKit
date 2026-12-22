import SwiftUI

/// How the price labels in a part of an app present a price that's lower than the one it sold at before: as any
/// price, or as a deal.
///
/// Set it with `priceTone(_:)`:
///
/// ```swift
/// PriceLabel(offer.price, original: offer.mrp)
///     .priceTone(.deal)
/// ```
public enum PriceTone: Sendable, Hashable, CaseIterable {
    /// The amount in its text role's colour, as every price. The default.
    case regular
    /// The amount in the deal's tone, the accent unless ``PriceLabelTokens`` say another, wherever the label strikes a
    /// higher price it sold at before; a price with nothing to compare stays regular.
    case deal
}

extension View {
    /// Sets how the price labels in this view present a price that's lower than the one it sold at before: as any
    /// price, the default, or as a deal.
    ///
    /// ```swift
    /// DealsShelf()
    ///     .priceTone(.deal)
    /// ```
    ///
    /// A deal's tone shows only beside a real reference price: a label draws it only where it strikes through an
    /// original price higher than the one to pay, so the struck price and the discount say it's a deal as well as the
    /// colour, to everyone and to VoiceOver, which reads the label as it does without it. Give a label only a price the
    /// product really sold at. It writes nothing to the log.
    ///
    /// - Made of: the setting the price labels under it read.
    /// - Used by: an app's offers, deals and sale prices.
    public func priceTone(_ tone: PriceTone) -> some View {
        environment(\.priceTone, tone)
    }
}

extension EnvironmentValues {
    /// How the price labels here present a deal: ``PriceTone/regular`` unless a view above set another with
    /// `priceTone(_:)`.
    @Entry var priceTone = PriceTone.regular
}
