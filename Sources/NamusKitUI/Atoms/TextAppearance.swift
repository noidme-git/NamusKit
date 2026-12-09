import SwiftUI

/// Gives text a font and a colour as the environment does, not as attributes of the `Text` itself, so a `Text` the
/// caller has already styled keeps its own font and colour. The molecules style the `Text` values they're given this
/// way.
struct TextAppearance: ViewModifier {
    let style: Font.TextStyle
    let weight: Font.Weight?
    let color: Color

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        let font = theme.typography.font(style)
        content
            .font(weight.map { font.weight($0) } ?? font)
            .foregroundStyle(color)
    }
}

extension View {
    /// Text in the theme's font for `style`, in `color`, unless the text sets its own.
    func textAppearance(_ style: Font.TextStyle, weight: Font.Weight? = nil, color: Color) -> some View {
        modifier(TextAppearance(style: style, weight: weight, color: color))
    }
}
