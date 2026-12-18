import SwiftUI

/// Values that change how carousels lay out their parts: the space between the pages and the indicator under them.
/// ``Carousel`` draws with them; its indicator takes its own look from ``PageIndicatorTokens``.
///
/// Every value is optional: nil keeps the theme's own, worked out where the carousel is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductPhotos()
///     .componentTokens(\.carousel, CarouselTokens(spacing: 4))
/// ```
public struct CarouselTokens: Sendable, Hashable {
    /// The space between the pages and the indicator. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates carousel tokens; a value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between the pages and the indicator.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// The space between the pages and the indicator in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CarouselTokens) -> CarouselTokens {
        CarouselTokens(spacing: overrides.spacing ?? spacing)
    }
}
