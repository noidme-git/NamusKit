import SwiftUI

/// Values that change how cooldown buttons look: the tone of their text button, and the space between the title and
/// the time left. ``CooldownButton`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it. Colours are tones, never colours, so the theme's checks cover them.
///
/// ```swift
/// VerifyScreen()
///     .componentTokens(\.cooldownButton, CooldownButtonTokens(tone: .success))
/// ```
public struct CooldownButtonTokens: Sendable, Hashable {
    /// The tone the button's title is drawn in. Nil: the accent.
    public var tone: Tone?
    /// The space between the title and the time left. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates cooldown button tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - tone: The tone the button's title is drawn in.
    ///   - spacing: The space between the title and the time left.
    public init(tone: Tone? = nil, spacing: CGFloat? = nil) {
        self.tone = tone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CooldownButtonTokens) -> CooldownButtonTokens {
        CooldownButtonTokens(tone: overrides.tone ?? tone, spacing: overrides.spacing ?? spacing)
    }

    /// The tone the title is drawn in.
    var resolvedTone: Tone {
        tone ?? .accent
    }

    /// The space between the title and the time left in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }
}
