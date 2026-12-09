import CoreGraphics

/// The sizes of a slider's parts besides the thumb's side, which the theme's density gives
/// (``Theme/Density/controlSide(_:)``), and how far they grow with Dynamic Type.
enum SliderMetrics {
    /// The track's thickness at the default text size: a line's weight, the same at every density.
    static let trackThickness: CGFloat = 4
    /// How far the parts grow with Dynamic Type: with the text, up to half as large again.
    static let growth = DynamicTypeGrowth.halfAgain
    /// How much a thumb grows while it's dragged, where it settles as the kit's controls do.
    static let draggingScale: CGFloat = 1.15
}
