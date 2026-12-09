import SwiftUI

/// What a piece of text is for, which decides its font and its colour together: a title, a caption, a price, a
/// warning.
///
/// Give text a role with `textRole(_:)` rather than a font and a colour of its own. The font is the theme's, at one
/// of the system's text styles, so it follows the brand's type and Dynamic Type; the colour is one of the palette's
/// text colours, which read on every surface and fill of the theme at WCAG AA (4.5:1), or AAA (7:1) with Increase
/// Contrast.
///
/// ```swift
/// VStack(alignment: .leading) {
///     Text(product.name).textRole(.headline)
///     Text(product.brand).textRole(.secondary)
/// }
/// ```
public enum TextRole: Sendable, Hashable, CaseIterable {
    /// The title of a screen's section or a card: the title 2 style.
    case title
    /// A short heading or a row's title: the headline style.
    case headline
    /// Running text: the body style.
    case body
    /// A small note under or beside something, in the quieter text colour: the caption style.
    case caption
    /// Fine print, such as terms or a source, in the quieter text colour: the footnote style.
    case footnote
    /// A supporting line, such as a subtitle or a detail, in the quieter text colour: the subheadline style.
    case secondary
    /// Running text that stands out, in a heavier weight: the body style, semibold.
    case emphasis
    /// An amount of money, in a heavier weight with digits of one width, so prices line up: the body style, semibold.
    case price
    /// A warning or a failure, in danger's text colour: the subheadline style. Say what went wrong in its words too;
    /// colour alone doesn't tell everyone.
    case danger

    /// The system text style the role's font is sized by.
    var textStyle: Font.TextStyle {
        switch self {
        case .title: .title2
        case .headline: .headline
        case .body, .emphasis, .price: .body
        case .caption: .caption
        case .footnote: .footnote
        case .secondary, .danger: .subheadline
        }
    }

    /// The weight the role sets, or nil to keep the weight the text style has.
    var weight: Font.Weight? {
        switch self {
        case .title, .emphasis, .price: .semibold
        case .headline, .body, .caption, .footnote, .secondary, .danger: nil
        }
    }

    /// Whether the role's digits are all one width, so amounts in a column line up.
    var usesMonospacedDigits: Bool {
        self == .price
    }

    /// The role's font in `typography`.
    func font(in typography: Typography) -> Font {
        let font = typography.font(textStyle)
        let weighted = weight.map { font.weight($0) } ?? font
        return usesMonospacedDigits ? weighted.monospacedDigit() : weighted
    }

    /// The role's colour in `palette`: always one of the palette's text colours.
    func color<Value>(in palette: Palette<Value>) -> Value {
        switch self {
        case .title, .headline, .body, .emphasis, .price: palette.primaryText
        case .caption, .footnote, .secondary: palette.secondaryText
        case .danger: palette.danger.text
        }
    }
}

extension View {
    /// Draws text in the font and colour the theme gives `role`, unless the text sets its own.
    ///
    /// The font and colour are given as the environment gives them, so a `Text` that already has a font or a colour
    /// keeps it, and every `Text` below takes the role. The modifier only draws, and writes nothing to the log.
    ///
    /// ```swift
    /// Text("Delivered by Friday").textRole(.secondary)
    /// ```
    public func textRole(_ role: TextRole) -> some View {
        modifier(TextRoleModifier(role: role))
    }
}

private struct TextRoleModifier: ViewModifier {
    let role: TextRole

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .font(role.font(in: theme.typography))
            .foregroundStyle(role.color(in: theme.palette))
    }
}

#Preview {
    EveryThemePreview {
        VStack(alignment: .leading) {
            ForEach(TextRole.allCases, id: \.self) { role in
                Text(verbatim: "\(role)").textRole(role)
            }
        }
    }
}
