import SwiftUI

/// Values that change how a facet's section is laid out: the space between the facet's heading and its control.
/// ``FacetSection`` draws with them; its chips, slider, ratings and list take their own looks from their tokens.
///
/// Every value is optional: nil keeps the theme's own, worked out where the section is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// FiltersSheet()
///     .componentTokens(\.facetSection, FacetSectionTokens(spacing: 12))
/// ```
public struct FacetSectionTokens: Sendable, Hashable {
    /// The space between the facet's heading and its control. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates facet section tokens; a value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the facet's heading and its control.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: FacetSectionTokens) -> FacetSectionTokens {
        FacetSectionTokens(spacing: overrides.spacing ?? spacing)
    }
}
