import SwiftUI

/// Values that change how theme pickers look: the space between each family's sample, and the space inside each
/// sample. ``ThemePicker`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. Lengths are in points at the regular density, before the
/// theme's density scales them.
///
/// ```swift
/// AppearanceSettings()
///     .componentTokens(\.themePicker, ThemePickerTokens(spacing: 20))
/// ```
///
/// Each sample is as large as what it shows, a card and two bubbles drawn in its own family, so no width is set here.
/// The chosen family shows a filled selection mark, never only a colour. Whatever the values, each sample takes taps
/// over at least ``HitArea/minimumSize``.
public struct ThemePickerTokens: Sendable, Hashable {
    /// The space between two families' samples. Nil: the theme's medium space.
    public var spacing: CGFloat?
    /// The space inside each sample, round its card and bubbles. Nil: the theme's small space.
    public var samplePadding: CGFloat?

    /// Creates theme picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between two families' samples.
    ///   - samplePadding: The space inside each sample, round its card and bubbles.
    public init(spacing: CGFloat? = nil, samplePadding: CGFloat? = nil) {
        self.spacing = spacing
        self.samplePadding = samplePadding
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ThemePickerTokens) -> ThemePickerTokens {
        ThemePickerTokens(
            spacing: overrides.spacing ?? spacing,
            samplePadding: overrides.samplePadding ?? samplePadding
        )
    }

    /// The space between two samples in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }

    /// The space inside a sample in `theme`.
    func samplePadding(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(samplePadding, in: theme, standard: theme.spacing.small)
    }
}
