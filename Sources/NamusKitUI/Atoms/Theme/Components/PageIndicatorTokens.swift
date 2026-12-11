import SwiftUI

/// Values that change how page indicators look: the space between their dots or bars, how large the dots are, the
/// tone of the current page, and how many dots show before the row scrolls with the page. ``PageIndicator`` draws
/// with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the indicator is drawn. The space is in points
/// at the regular density, before the theme's density scales it.
///
/// ```swift
/// Onboarding()
///     .componentTokens(\.pageIndicator, PageIndicatorTokens(dotSize: .large, maximumVisibleDots: 5))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, the indicator takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus ring, and at
/// least three dots show.
public struct PageIndicatorTokens: Sendable, Hashable {
    /// The space between the dots or bars. Nil: the theme's small space.
    public var spacing: CGFloat?
    /// How large the dots are. Nil: ``IndicatorDot/Size/regular``.
    public var dotSize: IndicatorDot.Size?
    /// The tone of the current page's dot, and of the bars' filled part. Nil: the accent.
    public var tone: Tone?
    /// How many dots show at most; past it, the dots around the current page show, and the ones at the ends shrink.
    /// Nil: 7. Never fewer than 3.
    public var maximumVisibleDots: Int?

    /// Creates page indicator tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between the dots or bars.
    ///   - dotSize: How large the dots are.
    ///   - tone: The tone of the current page.
    ///   - maximumVisibleDots: How many dots show at most.
    public init(
        spacing: CGFloat? = nil,
        dotSize: IndicatorDot.Size? = nil,
        tone: Tone? = nil,
        maximumVisibleDots: Int? = nil
    ) {
        self.spacing = spacing
        self.dotSize = dotSize
        self.tone = tone
        self.maximumVisibleDots = maximumVisibleDots
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PageIndicatorTokens) -> PageIndicatorTokens {
        PageIndicatorTokens(
            spacing: overrides.spacing ?? spacing,
            dotSize: overrides.dotSize ?? dotSize,
            tone: overrides.tone ?? tone,
            maximumVisibleDots: overrides.maximumVisibleDots ?? maximumVisibleDots
        )
    }

    /// The least number of dots that show, so the current page always has one on each side.
    static let leastVisibleDots = 3

    /// The space between the dots or bars in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.small, in: theme)
    }

    /// The tone of the current page.
    var resolvedTone: Tone {
        tone ?? .accent
    }

    /// How many dots show at most, never fewer than ``leastVisibleDots``.
    var resolvedMaximumVisibleDots: Int {
        max(maximumVisibleDots ?? 7, Self.leastVisibleDots)
    }
}
