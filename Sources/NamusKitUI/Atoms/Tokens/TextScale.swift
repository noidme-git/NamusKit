import SwiftUI

/// How large text is drawn where a view is, as a multiple of its size at the default text size: 1 at the default
/// size, more at larger ones.
///
/// The one probe the kit's controls and marks read Dynamic Type through, but for what's part of the glyphs, which grows
/// as the type does: see ``TypeScale``. Each sizes itself from it through a ``DynamicTypeGrowth``, which keeps the
/// growth within its limit:
///
/// ```swift
/// @TextScale(relativeTo: .caption) private var textScale
///
/// var body: some View {
///     let side = DynamicTypeGrowth.twice.scaled(24, textScale: textScale)
///     ...
/// }
/// ```
@propertyWrapper
struct TextScale: DynamicProperty {
    /// The text's size as a percentage of its default size: SwiftUI scales a metric, so it reads a hundred, which
    /// keeps the fraction's precision, and the wrapper divides it back.
    @ScaledMetric private var percent: CGFloat

    /// The scale of text in `textStyle`.
    init(relativeTo textStyle: Font.TextStyle = .body) {
        _percent = ScaledMetric(wrappedValue: 100, relativeTo: textStyle)
    }

    /// How large text is drawn here, as a multiple of its default size.
    var wrappedValue: CGFloat {
        percent / 100
    }
}
