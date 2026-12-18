import SwiftUI

/// Values that change how payment methods' rows look: the side of the logo, and the tone of the badge.
/// ``PaymentMethodRow`` draws with them; its row takes its spacing from the theme, as every ``ListRow`` does.
///
/// Every value is optional: nil keeps the theme's own, worked out where the row is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// CheckoutPayment()
///     .componentTokens(\.paymentMethodRow, PaymentMethodRowTokens(logoSide: 40, badgeTone: .success))
/// ```
public struct PaymentMethodRowTokens: Sendable, Hashable {
    /// The side of the square the logo fits in, before it grows with the text. Nil: the theme's large control's side.
    public var logoSide: CGFloat?
    /// The tone the badge is filled in. Nil: the accent.
    public var badgeTone: Tone?

    /// Creates payment method row tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - logoSide: The side of the square the logo fits in.
    ///   - badgeTone: The tone the badge is filled in.
    public init(logoSide: CGFloat? = nil, badgeTone: Tone? = nil) {
        self.logoSide = logoSide
        self.badgeTone = badgeTone
    }

    /// The logo's side in `theme`, at the default text size.
    func logoSide(in theme: ResolvedTheme) -> CGFloat {
        logoSide.map { Spacing.onGrid(TokenSafety.length($0) * theme.density.scale) }
            ?? theme.sizes.controlSide(.large)
    }

    /// The tone the badge is filled in.
    var resolvedBadgeTone: Tone {
        badgeTone ?? .accent
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PaymentMethodRowTokens) -> PaymentMethodRowTokens {
        PaymentMethodRowTokens(
            logoSide: overrides.logoSide ?? logoSide,
            badgeTone: overrides.badgeTone ?? badgeTone
        )
    }
}
