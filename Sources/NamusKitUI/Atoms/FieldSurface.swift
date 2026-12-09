import SwiftUI

extension View {
    /// Draws a text field (or a secure field, a text editor, or another input) as a field: padded for the theme's
    /// density, at least as tall as a row, on the theme's ``SurfaceRole/field`` surface. At rest its edge is the
    /// theme's field edge, which people can see at 3:1 on any background where there is one; while focused it's the
    /// accent, and while invalid, danger.
    ///
    /// It replaces the field's own border, so the field takes `.textFieldStyle(.plain)`. Pass the focus from the
    /// field's `@FocusState`, and say why a field is invalid in words near it: colour alone doesn't tell everyone.
    ///
    /// ```swift
    /// TextField("Email", text: $email)
    ///     .focused($isEmailFocused)
    ///     .fieldSurface(isFocused: isEmailFocused, isInvalid: !email.isEmpty && !isValid(email))
    /// ```
    ///
    /// For an input with its own layout, such as one box of a code, draw it on `.surface(.field, isFocused:isInvalid:)`
    /// instead.
    public func fieldSurface(isFocused: Bool = false, isInvalid: Bool = false) -> some View {
        modifier(FieldSurfaceModifier(isFocused: isFocused, isInvalid: isInvalid))
    }
}

/// A text field's layout around the field surface.
private struct FieldSurfaceModifier: ViewModifier {
    let isFocused: Bool
    let isInvalid: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, theme.spacing.medium)
            .padding(.vertical, theme.spacing.small)
            .frame(minHeight: theme.density.minimumRowHeight)
            .surface(.field, isFocused: isFocused, isInvalid: isInvalid, isInteractive: true)
            .animation(
                theme.motion.animation(.quick),
                value: SurfaceEdge(isSelected: false, isFocused: isFocused, isInvalid: isInvalid)
            )
    }
}
