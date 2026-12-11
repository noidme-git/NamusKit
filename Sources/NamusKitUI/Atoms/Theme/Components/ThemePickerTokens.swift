import SwiftUI

/// Values that change how theme pickers look: the width of each family's little preview, and the space between the
/// previews. ``ThemePicker`` draws with them.
///
/// Every value is optional: nil keeps the theme's own. Lengths are in points at the regular density, before the
/// theme's density scales them.
///
/// ```swift
/// AppearanceSettings()
///     .componentTokens(\.themePicker, ThemePickerTokens(previewWidth: 120))
/// ```
///
/// The chosen family shows a checkmark, never only a border colour. Whatever the values, each preview takes taps over
/// at least ``HitArea/minimumSize``.
public struct ThemePickerTokens: Sendable, Hashable {
    /// The width of each family's preview, in points. Nil: 96 points.
    public var previewWidth: CGFloat?
    /// The space between two previews. Nil: the theme's medium space.
    public var spacing: CGFloat?

    /// Creates theme picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - previewWidth: The width of each family's preview, in points.
    ///   - spacing: The space between two previews.
    public init(previewWidth: CGFloat? = nil, spacing: CGFloat? = nil) {
        self.previewWidth = previewWidth
        self.spacing = spacing
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: ThemePickerTokens) -> ThemePickerTokens {
        ThemePickerTokens(previewWidth: overrides.previewWidth ?? previewWidth, spacing: overrides.spacing ?? spacing)
    }

    /// The width of each preview in `theme`.
    func previewWidth(in theme: ResolvedTheme) -> CGFloat {
        max(Spacing.onGrid(TokenSafety.length(previewWidth ?? 96) * theme.density.scale), HitArea.minimumSize)
    }

    /// The space between two previews in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.medium)
    }
}
