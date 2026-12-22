import SwiftUI

/// A ``Swatch`` of a ``SwatchFill``: the colour as it is, or the pattern's image loaded through the app's
/// ``ImageLoader``.
///
/// The one place a fill becomes a swatch, so a picker's swatches and a card's read alike. It only draws: a pattern
/// that fails to load shows the failed placeholder, never a button of its own to try again, since the swatch sits in
/// the picker's button and a tap on it chooses. Its image writes its own loads, under "ui.loaded-image".
///
/// - Made of: a ``Swatch`` around a fill's face, with a ``LoadedImage`` for a pattern.
/// - Used by: ``ProductCard`` and ``SwatchPicker``.
struct FilledSwatch: View {
    let fill: SwatchFill
    var isSelected = false
    var isAvailable = true

    var body: some View {
        Swatch(isSelected: isSelected, isAvailable: isAvailable) {
            SwatchFace(fill: fill)
        }
    }
}

/// What a ``SwatchFill`` shows inside a swatch or a swatch picker's tile: the colour as it is, or the pattern's image
/// as it loads, the failed placeholder where it can't.
///
/// The one place a fill becomes a face, so a swatch and a tile of the same fill look alike.
///
/// - Made of: the colour, or a ``LoadedImage``.
/// - Used by: ``ProductCard`` and ``SwatchPicker``.
struct SwatchFace: View {
    let fill: SwatchFill

    var body: some View {
        switch fill {
        case .color(let color):
            color
        case .image(let reference):
            LoadedImage(reference, failure: .placeholder)
        }
    }
}
