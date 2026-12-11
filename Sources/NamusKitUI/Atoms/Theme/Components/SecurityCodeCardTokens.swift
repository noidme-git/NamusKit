import SwiftUI

/// Values that change how security code cards look: the side of their code image, how many digits a group of the
/// code holds, and the space between their parts. ``SecurityCodeCard`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. Lengths are in points at the regular density, before the
/// theme's density scales them.
///
/// ```swift
/// VerifyScreen()
///     .componentTokens(\.securityCodeCard, SecurityCodeCardTokens(codeImageSide: 160))
/// ```
///
/// The code image keeps its quiet edge whatever the side, so it still scans; a changed code says so in words, so the
/// warning never shows by colour alone.
public struct SecurityCodeCardTokens: Sendable, Hashable {
    /// The side of the code image, in points. Nil: 200 points.
    public var codeImageSide: CGFloat?
    /// How many digits each group of the written code holds. Nil: five.
    public var groupLength: Int?
    /// The space between the card's parts. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates security code card tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - codeImageSide: The side of the code image, in points.
    ///   - groupLength: How many digits each group of the written code holds.
    ///   - spacing: The space between the card's parts.
    public init(codeImageSide: CGFloat? = nil, groupLength: Int? = nil, spacing: CGFloat? = nil) {
        self.codeImageSide = codeImageSide
        self.groupLength = groupLength
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SecurityCodeCardTokens) -> SecurityCodeCardTokens {
        SecurityCodeCardTokens(
            codeImageSide: overrides.codeImageSide ?? codeImageSide,
            groupLength: overrides.groupLength ?? groupLength,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The side of the code image in `theme`.
    func codeImageSide(in theme: ResolvedTheme) -> CGFloat {
        Spacing.onGrid(TokenSafety.length(codeImageSide ?? 200) * theme.density.scale)
    }

    /// How many digits each group holds: at least one.
    var resolvedGroupLength: Int {
        max(groupLength ?? 5, 1)
    }

    /// The space between the card's parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
