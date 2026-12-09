import SwiftUI

/// One box of a code entry, such as one digit of a six-digit verification code.
///
/// The box is drawn on the theme's ``SurfaceRole/field`` surface, in the field's shape and edges: at rest the theme's
/// field edge, focused the accent's, and invalid danger's, even while focused. The character is in the theme's
/// `.title2` type, with digits of one width. Empty and focused, it shows a caret in the accent's colour, where the
/// next character goes. Every box is as wide as a digit, with the theme's space around it, so boxes line up whatever
/// they hold, and they grow with Dynamic Type.
///
/// ```swift
/// HStack(spacing: theme.spacing.small) {
///     ForEach(0..<6, id: \.self) { index in
///         DigitBox(
///             character: code.dropFirst(index).first,
///             isFocused: isFocused && index == min(code.count, 5),
///             isInvalid: isRejected
///         )
///     }
/// }
/// ```
///
/// It's a part of a code field, not a field itself: the field owns the text, the focus and the keyboard, is the one
/// element VoiceOver reads, and writes the field's state to the log once. So VoiceOver skips the box, and it writes
/// nothing to the log, and never the code.
public struct DigitBox: View {
    private let character: Character?
    private let isFocused: Bool
    private let isInvalid: Bool

    /// Creates a box.
    ///
    /// - Parameters:
    ///   - character: The character typed in this box; nil while it's empty.
    ///   - isFocused: Whether the next character goes here.
    ///   - isInvalid: Whether the code was rejected.
    public init(character: Character?, isFocused: Bool = false, isInvalid: Bool = false) {
        self.character = character
        self.isFocused = isFocused
        self.isInvalid = isInvalid
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The box.
    public var body: some View {
        DigitBoxLook.sizingDigit
            .hidden()
            .overlay {
                switch DigitBoxLook.content(character: character, isFocused: isFocused) {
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
            .font(theme.typography.font(.title2).weight(.semibold).monospacedDigit())
            .padding(.horizontal, theme.spacing.medium)
            .padding(.vertical, theme.spacing.small)
            .frame(minHeight: theme.density.minimumRowHeight)
            .surface(.field, isFocused: isFocused, isInvalid: isInvalid, isInteractive: true)
            .animation(
                theme.motion.animation(.quick),
                value: SurfaceEdge(isSelected: false, isFocused: isFocused, isInvalid: isInvalid)
            )
            .accessibilityHidden(true)
    }
}

/// What a box shows, by what's typed in it and its focus.
enum DigitBoxLook {
    /// What shows in a box.
    enum Content: Hashable {
        /// The typed character.
        case character(Character)
        /// A caret: the box is empty, and the next character goes here.
        case caret
        /// Nothing.
        case empty
    }

    /// The text a box is sized by, hidden: one digit, so every box is as wide as the widest digit.
    static var sizingDigit: Text {
        Text(verbatim: "0")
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

#Preview("Digit box") {
    ThemesPreview {
        DigitBox(character: "4")
        DigitBox(character: nil, isFocused: true)
        DigitBox(character: nil)
        DigitBox(character: "7", isInvalid: true)
    }
}
