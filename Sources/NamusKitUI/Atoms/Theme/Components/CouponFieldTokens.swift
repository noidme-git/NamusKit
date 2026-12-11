import SwiftUI

/// Values that change how coupon fields look: the space between their parts, the size of their button, and the symbols
/// beside an applied and a refused code. ``CouponField`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the field is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutSummary()
///     .componentTokens(\.couponField, CouponFieldTokens(appliedSymbol: "tag.fill"))
/// ```
public struct CouponFieldTokens: Sendable, Hashable {
    /// The space between the field and its button, and above the line under them. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The control size of the Apply and Remove buttons. Nil: regular.
    public var buttonControlSize: ControlSize?
    /// The SF Symbol before an applied code and its message. Nil: a check in a circle, "checkmark.circle.fill".
    public var appliedSymbol: String?
    /// The SF Symbol before the reason a code was refused. Nil: "exclamationmark.circle.fill".
    public var rejectedSymbol: String?

    /// Creates coupon field tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the field and its button, and above the line under them.
    ///   - buttonControlSize: The control size of the Apply and Remove buttons.
    ///   - appliedSymbol: The SF Symbol before an applied code and its message.
    ///   - rejectedSymbol: The SF Symbol before the reason a code was refused.
    public init(
        spacing: CGFloat? = nil,
        buttonControlSize: ControlSize? = nil,
        appliedSymbol: String? = nil,
        rejectedSymbol: String? = nil
    ) {
        self.spacing = spacing
        self.buttonControlSize = buttonControlSize
        self.appliedSymbol = appliedSymbol
        self.rejectedSymbol = rejectedSymbol
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CouponFieldTokens) -> CouponFieldTokens {
        CouponFieldTokens(
            spacing: overrides.spacing ?? spacing,
            buttonControlSize: overrides.buttonControlSize ?? buttonControlSize,
            appliedSymbol: overrides.appliedSymbol ?? appliedSymbol,
            rejectedSymbol: overrides.rejectedSymbol ?? rejectedSymbol
        )
    }
}
