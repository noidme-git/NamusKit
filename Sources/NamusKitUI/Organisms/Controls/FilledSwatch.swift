import SwiftUI

/// A ``Swatch`` of a ``SwatchFill``: the colour as it is, or the pattern's image loaded through the app's
/// ``ImageLoader``.
///
/// The one place a fill becomes a swatch, so a picker's swatches and a card's read alike. It only draws; its image
/// writes its own loads, under "ui.loaded-image".
///
/// - Made of: a ``Swatch``, with a ``LoadedImage`` for a pattern.
/// - Used by: ``ProductCard`` and ``SwatchPicker``.
struct FilledSwatch: View {
    let fill: SwatchFill
    var isSelected = false
    var isAvailable = true

    var body: some View {
        switch fill {
        case .color(let color):
            Swatch(color, isSelected: isSelected, isAvailable: isAvailable)
        case .image(let reference):
            Swatch(isSelected: isSelected, isAvailable: isAvailable) {
                LoadedImage(reference)
            }
        }
    }
}
