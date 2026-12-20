import SwiftUI

/// Values that change how filter sheets lay out: the space around their facets and between them. ``FilterSheet``
/// draws with them; its facets take ``FacetSectionTokens``, and its bar ``ActionBarTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the sheet is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// SearchScreen()
///     .componentTokens(\.filterSheet, FilterSheetTokens(spacing: 32))
/// ```
public struct FilterSheetTokens: Sendable, Hashable {
    /// The space around the facets. Nil: the theme's large space.
    public var padding: CGFloat?
    /// The space between the facets. Nil: the theme's large space.
    public var spacing: CGFloat?

    /// Creates filter sheet tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - padding: The space around the facets.
    ///   - spacing: The space between the facets.
    public init(padding: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.padding = padding
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FilterSheetTokens) -> FilterSheetTokens {
        FilterSheetTokens(padding: overrides.padding ?? padding, spacing: overrides.spacing ?? spacing)
    }
}
