import CoreGraphics

/// The sizes of a slider's thumb besides its side, which the theme's sizes give (``Theme/Sizes/controlSide(_:)``),
/// and how far it grows with Dynamic Type. The track's are ``TrackLook``'s.
enum SliderMetrics {
    /// How far the thumb grows with Dynamic Type: with the text, up to half as large again.
    static let growth = DynamicTypeGrowth.halfAgain
    /// How much a thumb grows while it's dragged, where it settles as the kit's controls do, unless its slider's tokens
    /// say otherwise (``RangeSliderTokens/draggingScale``).
    static let draggingScale: CGFloat = 1.15
}
