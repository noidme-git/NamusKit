import SwiftUI

/// Values that change how swatch pickers lay out their swatches: the space between them, and under the title, and the
/// side of a tile's face in the tile style. ``SwatchPicker`` draws with them; each swatch takes its own look from the
/// theme.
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
    /// The side of a tile's face, such as a photo of the product in that colour, in the tile style (``SwatchStyle``),
    /// at the default text size; it grows with Dynamic Type up to half as large again. Nil: 72 points.
    public var tileSide: CGFloat?

    /// Creates swatch picker tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - spacing: The space between swatches, between their lines, and under the title.
    ///   - tileSide: The side of a tile's face in the tile style.
    public init(spacing: CGFloat? = nil, tileSide: CGFloat? = nil) {
        self.spacing = spacing
        self.tileSide = tileSide
    }

    /// The space between swatches in `theme`.
    func spacing(in theme: ResolvedTheme) -> CGFloat {
        TokenSafety.spacing(spacing, in: theme, standard: theme.spacing.small)
    }

    /// The standard side of a tile's face, in points at the regular density and the default text size.
    static let standardTileSide: CGFloat = 72

    /// The side of a tile's face in `theme`, at the default text size: on the 2-point grid, at least 2 points.
    func tileSide(in theme: ResolvedTheme) -> CGFloat {
        Spacing.onGrid(TokenSafety.length(tileSide ?? Self.standardTileSide) * theme.density.scale)
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: SwatchPickerTokens) -> SwatchPickerTokens {
        SwatchPickerTokens(spacing: overrides.spacing ?? spacing, tileSide: overrides.tileSide ?? tileSide)
    }
}
