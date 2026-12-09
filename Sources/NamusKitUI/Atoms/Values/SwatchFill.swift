import SwiftUI

/// What a swatch shows: a colour or pattern something comes in.
///
/// ```swift
/// SwatchFill.color(Color(red: 0.1, green: 0.2, blue: 0.45))
/// SwatchFill.image(ImageReference(id: "pattern-paisley"))
/// ```
public enum SwatchFill: Sendable, Hashable {
    /// A plain colour.
    case color(Color)
    /// A pattern or a photo of the material, loaded by the app's ``ImageLoader``.
    case image(ImageReference)
}
