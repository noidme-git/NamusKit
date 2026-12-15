import SwiftUI

/// Values that change how rating breakdowns lay out their parts: the space around them inside the card, and between the
/// average, the bars and the button. ``RatingBreakdown`` draws with them; each bar takes its own look from
/// ``HistogramRowTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the breakdown is drawn. Lengths are in points
/// at the regular density, before the theme's density scales them.
///
/// ```swift
/// Reviews()
///     .componentTokens(\.ratingBreakdown, RatingBreakdownTokens(spacing: 4))
/// ```
public struct RatingBreakdownTokens: Sendable, Hashable {
    /// The space around the average, the bars and the button, inside the card. Nil: the theme's medium space.
    public var padding: CGFloat?
    /// The space between the average, each bar and the button. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates rating breakdown tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space around the parts, inside the card.
    ///   - spacing: The space between the average, each bar and the button.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
    }

    /// The space around the parts, inside the card, in `theme`.
    func padding(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(padding, in: theme, standard: theme.spacing.medium)
    }

    /// The space between the parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RatingBreakdownTokens) -> RatingBreakdownTokens {
        RatingBreakdownTokens(padding: overrides.padding ?? padding, spacing: overrides.spacing ?? spacing)
    }
}
