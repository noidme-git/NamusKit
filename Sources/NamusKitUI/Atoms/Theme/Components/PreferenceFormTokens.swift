import SwiftUI

/// Values that change how a form of preferences looks: the padding around its facets and the space between them.
/// ``PreferenceForm`` draws with them; each facet follows its own tokens and the bar ``ActionBarTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the form is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// PreferencesScreen()
///     .componentTokens(\.preferenceForm, PreferenceFormTokens(spacing: 16))
/// ```
public struct PreferenceFormTokens: Sendable, Hashable {
    /// The padding around the form's facets. Nil: the theme's large space.
    public var padding: CGFloat?
    /// The space between one facet and the next. Nil: the theme's large space.
    public var spacing: CGFloat?

    /// Creates preference form tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The padding around the form's facets.
    ///   - spacing: The space between one facet and the next.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PreferenceFormTokens) -> PreferenceFormTokens {
        PreferenceFormTokens(padding: overrides.padding ?? padding, spacing: overrides.spacing ?? spacing)
    }
}
