import SwiftUI

/// A colour or pattern something comes in, as an app describes it: a colour to draw, or a pattern's image to load.
///
/// ```swift
/// SwatchFill.color(Color(red: 0.1, green: 0.2, blue: 0.45))
/// SwatchFill.image(ImageReference(id: "pattern-paisley"))
/// ```
///
/// It's what a product or a variant holds, not what a ``Swatch`` takes: a swatch only draws what it's given, so a
/// colour goes to `Swatch(_:isSelected:isAvailable:)` as it is, and a pattern's image is loaded through the app's
/// ``ImageLoader`` by the view that shows the picker, then given to the swatch as its face.
public enum SwatchFill: Sendable, Hashable {
    /// A plain colour.
    case color(Color)
    /// A pattern or a photo of the material, for the app's ``ImageLoader`` to load.
    case image(ImageReference)
}
