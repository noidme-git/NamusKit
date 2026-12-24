import SwiftUI

/// Values that change how coupon fields look: the space between their parts. ``CouponField`` draws with them; its
/// symbols and buttons are a ``CheckedField``'s.
///
/// Every value is optional: nil keeps the theme's own, worked out where the field is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutSummary()
///     .componentTokens(\.couponField, CouponFieldTokens(spacing: 12))
/// ```
public struct CouponFieldTokens: Sendable, Hashable {
    /// The space between the field and its button, and above the line under them. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates coupon field tokens; each value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the field and its button, and above the line under them.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CouponFieldTokens) -> CouponFieldTokens {
        CouponFieldTokens(spacing: overrides.spacing ?? spacing)
    }
}
