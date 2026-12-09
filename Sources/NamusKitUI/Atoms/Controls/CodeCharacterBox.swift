import SwiftUI

/// One box of a code entry, such as one digit of a six-digit verification code.
///
/// The box is laid out and drawn as a field is, by `fieldLayout(isFocused:isInvalid:)`: on the theme's
/// ``SurfaceRole/field`` surface, at rest with the theme's field edge, focused the accent's, and invalid danger's, even
/// while focused. With Differentiate Without Color on, an invalid box also shows the field's invalid symbol inside its
/// top trailing corner, in the field's padding, since its edge differs from a focused one's only in colour. The
/// character is in the theme's `.title2` type, with digits of one width. Empty and focused, it shows a caret in the
/// accent's colour, where the next character goes. Every box of a code is as wide as the widest character its alphabet
/// holds, in Latin and in the digits of Devanagari, Tamil and Telugu, so boxes line up whatever they hold, and they
/// grow with Dynamic Type.
///
/// ```swift
/// HStack(spacing: theme.spacing.small) {
///     ForEach(0..<6, id: \.self) { index in
///         CodeCharacterBox(
///             character: code.dropFirst(index).first,
///             alphabet: .digits,
///             isFocused: isFocused && index == min(code.count, 5),
///             isInvalid: isRejected
///         )
///     }
/// }
/// ```
///
/// It's a part of a code field, kept inside the kit until an app needs to build its own: the field owns the text, the
/// focus and the keyboard, is the one element VoiceOver reads, and writes the field's state to the log once. So
/// VoiceOver skips the box, and it writes nothing to the log, and never the code.
struct CodeCharacterBox: View {
    private let character: Character?
    private let alphabet: CodeAlphabet
    private let isFocused: Bool
    private let isInvalid: Bool

    /// Creates a box.
    ///
    /// - Parameters:
    ///   - character: The character typed in this box; nil while it's empty.
    ///   - alphabet: The characters the code is made of, which decide how wide every box is.
    ///   - isFocused: Whether the next character goes here.
    ///   - isInvalid: Whether the code was rejected.
    init(character: Character?, alphabet: CodeAlphabet, isFocused: Bool = false, isInvalid: Bool = false) {
        self.character = character
        self.alphabet = alphabet
        self.isFocused = isFocused
        self.isInvalid = isInvalid
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let symbol = FieldLook.symbol(
            isInvalid: isInvalid,
            differentiatesWithoutColor: theme.differentiatesWithoutColor
        )
        ZStack {
            ForEach(alphabet.sizingCharacters, id: \.self) { character in
                Text(verbatim: String(character))
            }
        }
        .hidden()
        .overlay {
            switch CodeCharacterBoxLook.content(character: character, isFocused: isFocused) {
            case .character(let character):
                Text(verbatim: String(character))
            case .caret:
                Rectangle()
                    .fill(theme.palette.accent.text)
                    .frame(width: max(theme.borders.emphasized, .thin).points(displayScale: displayScale))
            case .empty:
                EmptyView()
            }
        }
        .textLook(CodeCharacterBoxLook.characterLook)
        .fieldLayout(isFocused: isFocused, isInvalid: isInvalid)
        .overlay(alignment: .topTrailing) {
            if let symbol {
                Icon(systemImage: symbol, coloring: .danger, textStyle: .caption)
                    .padding(theme.spacing.xxSmall)
            }
        }
        .viewAccessibility(CodeCharacterBoxLook.accessibility)
    }
}

/// The characters a code is made of: what decides how wide each of its boxes is.
enum CodeAlphabet: Hashable, CaseIterable {
    /// Digits only, as most verification codes are.
    case digits
    /// Letters and digits.
    case alphanumeric

    /// The characters every box is sized by, hidden, so it's as wide as the widest: the widest digit of each script
    /// the kit's languages write numbers in (Latin, Devanagari, Tamil and Telugu), whose widths differ from script to
    /// script, and for letters too, the widest capital letter of most typefaces.
    var sizingCharacters: [Character] {
        switch self {
        case .digits: Self.widestDigits
        case .alphanumeric: ["W"] + Self.widestDigits
        }
    }

    /// The widest of the digits 0 to 9 in Latin, Devanagari, Tamil and Telugu, one of each script, in the box's
    /// type: a box lays out these four rather than all forty on every keystroke. The tests measure all forty and
    /// fail if another digit grows wider.
    static let widestDigits: [Character] = ["0", "०", "௫", "౦"]
}

/// What a box shows, by what's typed in it and its focus, and what VoiceOver hears of it.
enum CodeCharacterBoxLook {
    /// What VoiceOver hears of a box: nothing, since the code field around it is the one element it reads, and never
    /// the code.
    static let accessibility = ViewAccessibility.hidden

    /// The type a box's character is in: the theme's `.title2` label type, with digits of one width.
    static let characterLook = TextLook(.label, textStyle: .title2, usesMonospacedDigits: true, coloring: .inherited)

    /// What shows in a box.
    enum Content: Hashable {
        /// The typed character.
        case character(Character)
        /// A caret: the box is empty, and the next character goes here.
        case caret
        /// Nothing.
        case empty
    }

    /// What a box holding `character`, focused or not, shows: the character, whatever the focus; a caret where it's
    /// empty and focused; else nothing.
    static func content(character: Character?, isFocused: Bool) -> Content {
        if let character {
            .character(character)
        } else if isFocused {
            .caret
        } else {
            .empty
        }
    }
}

#Preview("Code character box") {
    ThemesPreview {
        CodeCharacterBox(character: "4", alphabet: .digits)
        CodeCharacterBox(character: nil, alphabet: .digits, isFocused: true)
        CodeCharacterBox(character: nil, alphabet: .digits)
        CodeCharacterBox(character: "7", alphabet: .digits, isInvalid: true)
        CodeCharacterBox(character: "W", alphabet: .alphanumeric)
    }
}
