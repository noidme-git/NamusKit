import SwiftUI

/// Values that change how reaction strips look: how many reactions show before a "+2", the space between them, and
/// the tone the person's own reaction is drawn in. ``ReactionStrip`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it.
///
/// ```swift
/// Conversation()
///     .componentTokens(\.reactionStrip, ReactionStripTokens(maximumShown: 5))
/// ```
///
/// The colour is a tone, never a colour, so the theme's checks cover it (``Theme/verify(overrides:)``). Whatever the
/// values, each reaction takes taps over at least ``HitArea/minimumSize``.
public struct ReactionStripTokens: Sendable, Hashable {
    /// How many reactions show, most given first, before the rest are counted in one "+2" chip; at least one. Nil: 3.
    public var maximumShown: Int?
    /// The space between the reactions. Nil: the theme's extra-small space.
    public var spacing: CGFloat?
    /// The tone a reaction the person gave is drawn in. Nil: the accent.
    public var yoursTone: Tone?

    /// Creates reaction strip tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - maximumShown: How many reactions show before the rest are counted in one chip.
    ///   - spacing: The space between the reactions.
    ///   - yoursTone: The tone a reaction the person gave is drawn in.
    public init(maximumShown: Int? = nil, spacing: CGFloat? = nil, yoursTone: Tone? = nil) {
        self.maximumShown = maximumShown
        self.spacing = spacing
        self.yoursTone = yoursTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ReactionStripTokens) -> ReactionStripTokens {
        ReactionStripTokens(
            maximumShown: overrides.maximumShown ?? maximumShown,
            spacing: overrides.spacing ?? spacing,
            yoursTone: overrides.yoursTone ?? yoursTone
        )
    }

    /// How many reactions show before the rest are counted: at least one.
    var resolvedMaximumShown: Int {
        max(maximumShown ?? 3, 1)
    }

    /// The space between the reactions in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.densityLength(spacing, otherwise: theme.spacing.xSmall, in: theme)
    }

    /// The tone the person's own reaction is drawn in.
    var resolvedYoursTone: Tone {
        yoursTone ?? .accent
    }
}
