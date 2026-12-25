import CoreGraphics

/// How far a control or a mark grows with Dynamic Type: with the text, up to a limit, and never below its size at the
/// default text size.
///
/// The kit's controls read how large text is drawn with ``TextScale`` and size themselves through one of these, so
/// each grows by the same rule.
struct DynamicTypeGrowth: Hashable, Sendable {
    /// The most it grows, as a multiple of its size at the default text size.
    let maximum: CGFloat

    /// Up to half as large again: slider parts, swatches and gauges.
    static let halfAgain = DynamicTypeGrowth(maximum: 1.5)

    /// Up to twice the size: icon buttons and indicator dots.
    static let twice = DynamicTypeGrowth(maximum: 2)

    /// As far as the text grows, with no limit: the room text keeps for its own marks, which grow with it.
    static let withText = DynamicTypeGrowth(maximum: .infinity)

    /// `length` while text is drawn at `textScale` times its default size, in whole points: grown with larger text,
    /// up to ``maximum``, and kept for smaller text or a scale that isn't a finite number.
    func scaled(_ length: CGFloat, textScale: CGFloat) -> CGFloat {
        (length * factor(at: textScale)).rounded()
    }

    /// How many times its default size a part is while text is drawn at `textScale` times its default size: the
    /// text's scale, up to ``maximum``, and one for smaller text or a scale that isn't a finite number.
    func factor(at textScale: CGFloat) -> CGFloat {
        textScale.isFinite ? min(max(textScale, 1), maximum) : 1
    }
}
