import CoreGraphics

/// The sizes of a slider's parts: its thumb and its track, at the default text size, and how far they grow with
/// Dynamic Type.
enum SliderMetrics {
    /// The thumb's side at the default text size: the system slider's.
    static let thumbSide: CGFloat = 28
    /// The track's thickness at the default text size.
    static let trackThickness: CGFloat = 4
    /// How far the parts grow with Dynamic Type: with the text, up to half as large again.
    static let maximumGrowth: CGFloat = 1.5
    /// How much a thumb grows while it's dragged, where it settles as the kit's controls do.
    static let draggingScale: CGFloat = 1.15

    /// `length` while text is drawn at `textScale` times its default size, in whole points: grown with larger text,
    /// up to ``maximumGrowth``, and kept for smaller text.
    static func scaled(_ length: CGFloat, textScale: CGFloat) -> CGFloat {
        let growth = textScale.isFinite ? min(max(textScale, 1), maximumGrowth) : 1
        return (length * growth).rounded()
    }
}
