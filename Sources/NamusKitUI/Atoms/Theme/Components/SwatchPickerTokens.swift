import SwiftUI

/// Values that change how swatch pickers lay out their swatches: the space between them, and under the title.
/// ``SwatchPicker`` draws with them; each swatch takes its own look from the theme.
///
/// Every value is optional: nil keeps the theme's own, worked out where the picker is drawn. Lengths are in points at
/// the regular density, before the theme's density scales them.
///
/// ```swift
/// ProductOptions()
///     .componentTokens(\.swatchPicker, SwatchPickerTokens(spacing: 12))
/// ```
public struct SwatchPickerTokens: Sendable, Hashable {
    /// The space between swatches, between their lines, and under the title. Nil: the theme's small space.
    public var spacing: CGFloat?

    /// Creates swatch picker tokens; a value left out keeps the theme's.
    ///
    /// - Parameter spacing: The space between swatches, between their lines, and under the title.
    public init(spacing: CGFloat? = nil) {
        self.spacing = spacing
    }

    /// The space between swatches in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SwatchPickerTokens) -> SwatchPickerTokens {
        SwatchPickerTokens(spacing: overrides.spacing ?? spacing)
    }
}
