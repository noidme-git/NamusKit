import SwiftUI

/// Values that change how filter bars lay out their parts: the space between the filters button, the tokens and the
/// sort menu, and around them inside the bar. ``FilterBar`` draws with them; it sits on the theme's bar surface, and
/// each token takes its own look from ``FilterTokenTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the bar is drawn. Lengths are in points at the
/// regular density, before the theme's density scales them.
///
/// ```swift
/// Results()
///     .componentTokens(\.filterBar, FilterBarTokens(padding: 12))
/// ```
public struct FilterBarTokens: Sendable, Hashable {
    /// The space between the filters button, the tokens and the sort menu. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// The space around them, inside the bar. Nil: the theme's small space.
    public var padding: CGFloat?

    /// Creates filter bar tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the filters button, the tokens and the sort menu.
    ///   - padding: The space around them, inside the bar.
    public init(spacing: CGFloat? = nil, padding: CGFloat? = nil) {
        self.spacing = spacing
        self.padding = padding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FilterBarTokens) -> FilterBarTokens {
        FilterBarTokens(
            spacing: overrides.spacing ?? spacing,
            padding: overrides.padding ?? padding
        )
    }
}
