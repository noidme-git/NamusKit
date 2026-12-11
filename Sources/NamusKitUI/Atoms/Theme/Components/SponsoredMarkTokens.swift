import SwiftUI

/// Values that change how sponsored marks look: the tone of the mark, and the space between it and its explanation
/// button. ``SponsoredMark`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it. Colours are tones, never colours, so the theme's checks cover them.
///
/// ```swift
/// SearchResults()
///     .componentTokens(\.sponsoredMark, SponsoredMarkTokens(tone: .warning))
/// ```
public struct SponsoredMarkTokens: Sendable, Hashable {
    /// The tone the mark and its button are drawn in. Nil: the caption's quieter text colour, and the accent for the
    /// button.
    public var tone: Tone?
    /// The space between the mark and its explanation button. Nil: the theme's extra-extra-small space.
    public var spacing: CGFloat?

    /// Creates sponsored mark tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone the mark and its button are drawn in.
    ///   - spacing: The space between the mark and its explanation button.
    public init(tone: Tone? = nil, spacing: CGFloat? = nil) {
        self.tone = tone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SponsoredMarkTokens) -> SponsoredMarkTokens {
        SponsoredMarkTokens(tone: overrides.tone ?? tone, spacing: overrides.spacing ?? spacing)
    }

    /// The space between the mark and its button in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.xxSmall)
    }
}
