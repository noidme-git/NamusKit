import SwiftUI

/// How the swatch pickers in a part of an app draw their options: as small swatches that wrap onto lines, or as tiles
/// in one row that scrolls.
///
/// Set it with `swatchStyle(_:)`, for the pickers an app draws itself and those inside the kit's parts, such as a
/// ``VariantPicker``'s colours:
///
/// ```swift
/// VariantPicker(product.dimensions, selection: $choice)
///     .swatchStyle(.tile)
/// ```
public struct SwatchStyle: Sendable, Hashable {
    /// Whether each option is a tile, with its name and price under a larger face.
    let isTile: Bool

    /// Each option a ``Swatch``, in the shape of the theme's small controls, wrapping onto lines from the leading
    /// edge. The default.
    public static let automatic = SwatchStyle(isTile: false)

    /// Each option a tile: a larger face, such as a photo of the product in that colour, with the option's name and its
    /// own price under it, struck through and dimmed while it can't be had. The tiles sit in one row that scrolls.
    public static let tile = SwatchStyle(isTile: true)
}

extension View {
    /// Sets how the swatch pickers in this view draw their options: as swatches, the default, or as tiles.
    ///
    /// ```swift
    /// SwatchPicker(product.colours, selection: $colour)
    ///     .swatchStyle(.tile)
    /// ```
    ///
    /// In tiles, VoiceOver reads each option by its name, then its price where it has one, "Black, 79,900 Indian
    /// rupees, selected", and "Unavailable" after them while it can't be had; Voice Control answers to the name. The
    /// tiles grow with Dynamic Type, their words wrapping under them, and the row scrolls, from the leading edge, so
    /// it mirrors in right-to-left languages. The style writes nothing to the log; the pickers write their choices as
    /// they always do.
    ///
    /// - Made of: the setting the swatch pickers under it read.
    /// - Used by: an app's product pages, where each colour has its own photo or price.
    public func swatchStyle(_ style: SwatchStyle) -> some View {
        environment(\.swatchStyle, style)
    }
}

extension EnvironmentValues {
    /// How the swatch pickers here draw their options: ``SwatchStyle/automatic`` unless a view above set another with
    /// `swatchStyle(_:)`.
    @Entry var swatchStyle = SwatchStyle.automatic
}
