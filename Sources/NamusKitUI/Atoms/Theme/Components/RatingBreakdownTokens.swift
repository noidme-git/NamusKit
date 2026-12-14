import SwiftUI

/// Values that change how rating breakdowns lay out their parts: the space between the average, the bars and the
/// button. ``RatingBreakdown`` draws with them; each bar takes its own look from ``HistogramRowTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the breakdown is drawn. Lengths are in points
/// at the regular density, before the theme's density scales them.
///
/// ```swift
/// Reviews()
///     .componentTokens(\.ratingBreakdown, RatingBreakdownTokens(spacing: 4))
/// ```
public struct RatingBreakdownTokens: Sendable, Hashable {
    /// The space between the average, each bar and the button. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates rating breakdown tokens; a value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the average, each bar and the button.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// The space between the parts in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: RatingBreakdownTokens) -> RatingBreakdownTokens {
        RatingBreakdownTokens(spacing: overrides.spacing ?? spacing)
    }
}
