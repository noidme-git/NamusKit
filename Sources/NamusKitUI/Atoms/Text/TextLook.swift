import SwiftUI

/// How a piece of text looks in the theme: the system text style its font is sized by, the weight it sets, whether
/// its digits are all one width, and which of the palette's text colours it's drawn in.
///
/// The one place the kit turns those into a font and a colour. ``TextRole`` names the looks an app gives its own text;
/// the kit's views that style a `Text` an app hands them give it a look with `textLook(_:)`.
struct TextLook: Hashable, Sendable {
    /// Which of the palette's text colours text is drawn in. Each reads on every surface and fill of the theme.
    enum Coloring: Hashable, Sendable {
        /// The palette's main text colour.
        case primary
        /// The palette's quieter text colour.
        case secondary
        /// A tone's text colour.
        case tone(Tone)
        /// The colour of what the text sits on: a surface, which colours what's on it so it reads there, or the text
        /// around it.
        case inherited
    }

    /// The system text style the font is sized by, so it follows the brand's type and Dynamic Type.
    var textStyle: Font.TextStyle
    /// The weight the look sets, or nil to keep the weight the text style has.
    var weight: Font.Weight?
    /// Whether the digits are all one width, so amounts in a column line up.
    var usesMonospacedDigits: Bool
    /// The text colour.
    var coloring: Coloring

    /// Creates a look.
    ///
    /// - Parameters:
    ///   - textStyle: The system text style the font is sized by.
    ///   - weight: The weight the look sets; nil, the default, keeps the style's.
    ///   - usesMonospacedDigits: Whether the digits are all one width; false by default.
    ///   - coloring: The text colour; the palette's main one by default.
    init(
        _ textStyle: Font.TextStyle,
        weight: Font.Weight? = nil,
        usesMonospacedDigits: Bool = false,
        coloring: Coloring = .primary
    ) {
        self.textStyle = textStyle
        self.weight = weight
        self.usesMonospacedDigits = usesMonospacedDigits
        self.coloring = coloring
    }

    /// The look's font in `typography`.
    func font(in typography: Typography) -> Font {
        let font = typography.font(textStyle)
        let weighted = weight.map { font.weight($0) } ?? font
        return usesMonospacedDigits ? weighted.monospacedDigit() : weighted
    }

    /// The look's colour in `palette`: one of the palette's text colours, or nil to keep the colour of what the text
    /// sits on.
    func color<Value>(in palette: Palette<Value>) -> Value? {
        switch coloring {
        case .primary: palette.primaryText
        case .secondary: palette.secondaryText
        case .tone(let tone): palette[tone].text
        case .inherited: nil
        }
    }
}

extension View {
    /// Draws text in the font and colour the theme gives `look`, unless the text sets its own.
    ///
    /// The font and colour are given as the environment gives them, so a `Text` that already has a font or a colour
    /// keeps it, and every `Text` below takes the look.
    func textLook(_ look: TextLook) -> some View {
        modifier(TextLookModifier(look: look))
    }
}

private struct TextLookModifier: ViewModifier {
    let look: TextLook

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .font(look.font(in: theme.typography))
            .foregroundStyle(look.color(in: theme.palette).map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground))
    }
}
