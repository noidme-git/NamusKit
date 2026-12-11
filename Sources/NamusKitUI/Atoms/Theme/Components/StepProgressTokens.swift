import SwiftUI

/// Values that change how step bars look: the role of their step titles and the space between a marker and its title.
/// ``StepProgress`` draws with them; its markers and lines are ``StepMarker`` and ``StepConnector``.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Checkout()
///     .componentTokens(\.stepProgress, StepProgressTokens(titleTextRole: .footnote))
/// ```
public struct StepProgressTokens: Sendable, Hashable {
    /// The role the step titles are drawn in. Nil: ``TextRole/caption``.
    public var titleTextRole: TextRole?
    /// The space between a marker and its title. Nil: the theme's extra-small space.
    public var spacing: CGFloat?

    /// Creates step bar tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - titleTextRole: The role the step titles are drawn in.
    ///   - spacing: The space between a marker and its title.
    public init(titleTextRole: TextRole? = nil, spacing: CGFloat? = nil) {
        self.titleTextRole = titleTextRole
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: StepProgressTokens) -> StepProgressTokens {
        StepProgressTokens(
            titleTextRole: overrides.titleTextRole ?? titleTextRole,
            spacing: overrides.spacing ?? spacing
        )
    }

    /// The role the step titles are drawn in.
    var resolvedTitleTextRole: TextRole {
        titleTextRole ?? .caption
    }

    /// The space between a marker and its title in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.xSmall, in: theme)
    }
}
