import SwiftUI

/// Values that change how phone number fields look: the tone of the calling code's button, and the space between the
/// code and the number. ``PhoneField`` draws with them; its surface is the theme's ``SurfaceRole/field``.
///
/// Every value is optional: nil keeps the theme's own. The space is in points at the regular density, before the
/// theme's density scales it. Colours are tones, never colours, so the theme's checks cover them.
///
/// ```swift
/// SignInScreen()
///     .componentTokens(\.phoneField, PhoneFieldTokens(codeTone: .success))
/// ```
public struct PhoneFieldTokens: Sendable, Hashable {
    /// The tone the calling code's button and its flag are drawn in, as a text button. A fixed code isn't a button:
    /// it's drawn in the form field's affix look, from ``FormFieldTokens/affixTextRole``. Nil: the accent.
    public var codeTone: Tone?
    /// The space between the calling code and the number. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates phone field tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - codeTone: The tone the calling code is drawn in.
    ///   - spacing: The space between the calling code and the number.
    public init(codeTone: Tone? = nil, spacing: CGFloat? = nil) {
        self.codeTone = codeTone
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: PhoneFieldTokens) -> PhoneFieldTokens {
        PhoneFieldTokens(codeTone: overrides.codeTone ?? codeTone, spacing: overrides.spacing ?? spacing)
    }

    /// The tone the calling code is drawn in.
    var resolvedTone: Tone {
        codeTone ?? .accent
    }

    /// The space between the code and the number in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }
}
