import SwiftUI

/// Values that change how a delivery check lays out: the space between its field, its button and the estimate.
/// ``DeliveryCheck`` draws with them; its field, its facts and its words take their look from the theme and their own
/// tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the check is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductPage()
///     .componentTokens(\.deliveryCheck, DeliveryCheckTokens(spacing: 12))
/// ```
public struct DeliveryCheckTokens: Sendable, Hashable {
    /// The space between the field, its button and the estimate. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates delivery check tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the field, its button and the estimate.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: DeliveryCheckTokens) -> DeliveryCheckTokens {
        DeliveryCheckTokens(spacing: overrides.spacing ?? spacing)
    }
}
