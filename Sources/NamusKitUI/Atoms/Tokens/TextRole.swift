import SwiftUI

/// What a piece of text is for, which decides its font and its colour together: a title, a caption, a price, a
/// warning.
///
/// Give text a role with `textRole(_:)` rather than a font and a colour of its own. The font is the theme's, at one
/// of the system's text styles, so it follows the brand's type and Dynamic Type, in the weight the theme's
/// ``Typography`` gives the role (``Typography/weight(for:)``); the colour is one of the palette's text colours, which
/// read on every surface and fill of the theme at WCAG AA (4.5:1), or AAA (7:1) with Increase Contrast. The kit's own
/// views draw their words in these roles too, so a role's weight changes them all.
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
    /// A control's or a mark's words, such as a button's title or a badge's count, semibold: the body style, which a
    /// control sizes to its own control size.
    case label
    /// A short tag, such as a chip's title or the words beside a verification seal, medium weight: the subheadline
    /// style.
    case tag
    /// A few large words that stand over a picture, such as the word a swiped card shows, heavy: the title style.
    case display

    /// How text in the role looks: its text style, digits and colour, and its weight from the theme's type.
    var look: TextLook {
        TextLook(self)
    }

    /// The system text style the role is sized by.
    var textStyle: Font.TextStyle {
        switch self {
        case .title: .title2
        case .headline: .headline
        case .body, .emphasis, .price, .label: .body
        case .caption: .caption
        case .footnote: .footnote
        case .secondary, .danger, .tag: .subheadline
        case .display: .title
        }
    }

    /// The weight the role sets unless the theme's type gives another, or nil to keep its text style's own.
    var standardWeight: Font.Weight? {
        switch self {
        case .title, .emphasis, .price, .label: .semibold
        case .tag: .medium
        case .display: .heavy
        case .headline, .body, .caption, .footnote, .secondary, .danger: nil
        }
    }

    /// Whether the role's digits are all one width: a price's, so amounts line up.
    var usesMonospacedDigits: Bool {
        self == .price
    }

    /// Which of the palette's text colours the role is drawn in.
    var coloring: TextLook.Coloring {
        switch self {
        case .title, .headline, .body, .emphasis, .price, .label, .tag, .display: .primary
        case .caption, .footnote, .secondary: .secondary
        case .danger: .tone(.danger)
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
    ///
    /// It changes nothing VoiceOver reads. Don't use it for words over a picture: lay them on `legibilityScrim(edge:)`
    /// or a surface over media, which colour what's on them.
    ///
    /// - Made of: the theme's font for the role's text style and weight, and the palette's text colour for it.
    /// - Used by: the kit's text atoms, ``ListRow``, and an app's own text.
    public func textRole(_ role: TextRole) -> some View {
        textLook(role.look)
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            ForEach(TextRole.allCases, id: \.self) { role in
                Text(verbatim: "\(role)").textRole(role)
            }
        }
    }
}
