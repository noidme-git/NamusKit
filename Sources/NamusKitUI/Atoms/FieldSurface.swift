import SwiftUI

extension View {
    /// Draws a text field (or a secure field, a text editor, or another input) on the theme's field surface: a
    /// filled, rounded box at least ``HitArea/minimumSize`` tall. At rest its edge is the palette's
    /// ``Palette/outline``, which people can see at 3:1 on any background; while focused it's the accent, and while
    /// invalid, danger.
    ///
    /// It replaces the field's own border, so the field takes `.textFieldStyle(.plain)`. Pass the focus from the
    /// field's `@FocusState`, and say why a field is invalid in words near it: colour alone doesn't tell everyone.
    ///
    /// ```swift
    /// TextField("Email", text: $email)
    ///     .focused($isEmailFocused)
    ///     .fieldSurface(isFocused: isEmailFocused, isInvalid: !email.isEmpty && !isValid(email))
    /// ```
    public func fieldSurface(isFocused: Bool = false, isInvalid: Bool = false) -> some View {
        modifier(FieldSurfaceModifier(isFocused: isFocused, isInvalid: isInvalid))
    }
}

/// The outline of a field in each state.
enum FieldOutline: Hashable {
    case idle
    case focused
    case invalid

    /// An invalid field shows as invalid even while it's focused.
    init(isFocused: Bool, isInvalid: Bool) {
        self = isInvalid ? .invalid : isFocused ? .focused : .idle
    }

    /// The outline's width: a hairline at rest, wider when it means something.
    var lineWidth: CGFloat {
        self == .idle ? 1 : 2
    }

    /// The outline's colour in `palette`: at rest the edge of a control, which reads at 3:1 on every surface.
    func color<Value>(in palette: Palette<Value>) -> Value {
        switch self {
        case .idle: palette.outline
        case .focused: palette.accent.text
        case .invalid: palette.danger.text
        }
    }
}

private struct FieldSurfaceModifier: ViewModifier {
    let isFocused: Bool
    let isInvalid: Bool

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let palette = theme.palette
        let outline = FieldOutline(isFocused: isFocused, isInvalid: isInvalid)
        let shape = RoundedRectangle(cornerRadius: CornerRadius.medium, style: .continuous)
        content
            .textFieldStyle(.plain)
            .foregroundStyle(palette.primaryText)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small)
            .frame(minHeight: HitArea.minimumSize)
            .background(palette.fill, in: shape)
            .overlay(shape.strokeBorder(outline.color(in: palette), lineWidth: outline.lineWidth))
            .animation(Motion.quick.animation(reduceMotion: reduceMotion), value: outline)
    }
}
