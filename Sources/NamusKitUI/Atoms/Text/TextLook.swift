import SwiftUI

/// How a piece of text looks in the theme: the role whose weight it takes from the theme's type, the system text
/// style its font is sized by (or a fixed size, for type something else sizes), whether its digits are all one width,
/// and which of the palette's text colours it's drawn in.
///
/// The one place the kit turns a role into a font and a colour, so every weight the kit's own text takes is the
/// theme's. ``TextRole`` names the looks an app gives its own text; the kit's views that style a `Text` an app hands
/// them give it a look with `textLook(_:)`, starting from a role and changing its size, digits or colour, or take its
/// ``font(in:)`` where text is drawn without a view, as a watermark's is in a canvas. A
/// ``SwiftUI/View/textTone(_:)`` above turns a look's plain colour into a tone's (see ``toned(_:)``).
///
/// Every font comes from the theme's ``Typography``, which alone knows the brand's family and design. Three things
/// take a font from it with no role, each on purpose: the app-facing `textStyle(_:)`, which sets only a text style's
/// own font for words whose colour comes from elsewhere (a role would also bring the theme's weight for that role,
/// which such words don't ask for); the theme's body font, set once at the root; and an ``Icon`` sized by a text
/// style, which takes that style's font so its symbol matches the text beside it.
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

    /// The role whose weight the look takes from the theme's type.
    var role: TextRole
    /// The system text style the font is sized by, so it follows the brand's type and Dynamic Type.
    var textStyle: Font.TextStyle
    /// A size in points that doesn't follow Dynamic Type, for type something else sizes, such as the initials that
    /// fill an avatar's circle or an icon button's symbol; nil to size by ``textStyle``.
    var pointSize: CGFloat?
    /// Whether the digits are all one width, so amounts in a column line up.
    var usesMonospacedDigits: Bool
    /// The text colour.
    var coloring: Coloring

    /// Creates a look in `role`, with any of the role's size, digits and colour changed.
    ///
    /// - Parameters:
    ///   - role: The role whose weight the look takes, and whose text style, digits and colour it keeps unless
    ///     they're given.
    ///   - textStyle: The text style the font is sized by; the role's by default.
    ///   - pointSize: A fixed size in points, for type something other than text sizes; none by default.
    ///   - usesMonospacedDigits: Whether the digits are all one width; the role's choice by default.
    ///   - coloring: The text colour; the role's by default.
    init(
        _ role: TextRole,
        textStyle: Font.TextStyle? = nil,
        pointSize: CGFloat? = nil,
        usesMonospacedDigits: Bool? = nil,
        coloring: Coloring? = nil
    ) {
        self.role = role
        self.textStyle = textStyle ?? role.textStyle
        self.pointSize = pointSize
        self.usesMonospacedDigits = usesMonospacedDigits ?? role.usesMonospacedDigits
        self.coloring = coloring ?? role.coloring
    }

    /// The look's font in `typography`: its text style's, or its fixed size's, in the weight `typography` gives its
    /// role.
    func font(in typography: Typography) -> Font {
        let weight = typography.weight(for: role)
        let font: Font = if let pointSize {
            typography.font(size: pointSize, weight: weight ?? .regular)
        } else {
            weight.map { typography.font(textStyle).weight($0) } ?? typography.font(textStyle)
        }
        return usesMonospacedDigits ? font.monospacedDigit() : font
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

    /// The look in `tone`, as a ``SwiftUI/View/textTone(_:)`` above asks: the main and quieter text colours become the
    /// tone's, while a tone of the look's own and the colour of what it sits on stay; the same look for no tone.
    func toned(_ tone: Tone?) -> TextLook {
        guard let tone else { return self }
        var look = self
        switch coloring {
        case .primary, .secondary: look.coloring = .tone(tone)
        case .tone, .inherited: break
        }
        return look
    }
}

extension TextLook {
    /// A control's label at `textStyle`, in the label role's weight and the control's own colour: the kit's buttons.
    static func controlLabel(_ textStyle: Font.TextStyle) -> TextLook {
        TextLook(.label, textStyle: textStyle, coloring: .inherited)
    }

    /// A number or a few words on a small mark, at the caption size, in the label role's weight, with digits of one
    /// width and the mark's own colour: a badge's count, a step's number.
    static let markLabel = TextLook(.label, textStyle: .caption, usesMonospacedDigits: true, coloring: .inherited)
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
    @Environment(\.textTone) private var tone

    func body(content: Content) -> some View {
        content
            .font(look.font(in: theme.typography))
            .foregroundStyle(orInherited: look.toned(tone).color(in: theme.palette))
    }
}
