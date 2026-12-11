import SwiftUI

/// Values that change how security code cards look: how many characters a group of the written code holds, and the
/// space between the card's parts. ``SecurityCodeCard`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// VerifyScreen()
///     .componentTokens(\.securityCodeCard, SecurityCodeCardTokens(groupLength: 4))
/// ```
///
/// The code image fills the card's width, keeping its quiet edge, so it still scans; a changed code says so in words
/// with a warning symbol, so the warning never shows by colour alone.
public struct SecurityCodeCardTokens: Sendable, Hashable {
    /// How many characters each group of the written code holds. Nil: five.
    public var groupLength: Int?
    /// The space between the card's parts. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates security code card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - groupLength: How many characters each group of the written code holds.
    ///   - spacing: The space between the card's parts.
    public init(groupLength: Int? = nil, spacing: CGFloat? = nil) {
        self.groupLength = groupLength
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SecurityCodeCardTokens) -> SecurityCodeCardTokens {
        SecurityCodeCardTokens(
            groupLength: overrides.groupLength ?? groupLength,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// How many characters each group holds: at least one.
    var resolvedGroupLength: Int {
        max(groupLength ?? 5, 1)
    }

    /// The space between the card's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
