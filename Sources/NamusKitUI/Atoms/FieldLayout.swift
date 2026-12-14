import SwiftUI

extension View {
    /// Lays this view out as a field, and draws it as one, writing nothing: padded for the theme's density, at least as
    /// tall as a row, on the ``SurfaceRole/field`` surface, its edge moving in the theme's quick motion as its focus
    /// and validity change.
    ///
    /// The one owner of a field's layout: `fieldSurface(isFocused:isInvalid:)` uses it for a whole input, and a part of
    /// an input, such as one box of a code, uses it alone, since its owner writes the input's state once, not once
    /// per part.
    func fieldLayout(isFocused: Bool, isInvalid: Bool) -> some View {
        modifier(FieldLayout(isFocused: isFocused, isInvalid: isInvalid))
    }
}

/// A field's padding, height, surface and edge motion.
private struct FieldLayout: ViewModifier {
    let isFocused: Bool
    let isInvalid: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, FieldLook.horizontalPadding(theme.spacing))
            .padding(.vertical, FieldLook.verticalPadding(theme.spacing))
            .frame(minHeight: theme.density.minimumRowHeight)
            .surface(.field, isFocused: isFocused, isInvalid: isInvalid, isInteractive: true)
            .animation(
                theme.motion.animation(.quick),
                value: SurfaceEdge(isSelected: false, isFocused: isFocused, isInvalid: isInvalid)
            )
    }
}

/// A field's padding, and what marks its state besides its edge.
enum FieldLook {
    /// The space between a field's input and its leading and trailing edges, at the spacing `spacing`.
    static func horizontalPadding(_ spacing: Spacing) -> CGFloat {
        spacing.medium
    }

    /// The space between a field's input and its top and bottom edges, at the spacing `spacing`.
    static func verticalPadding(_ spacing: Spacing) -> CGFloat {
        spacing.small
    }

    /// The symbol after an input while it's invalid and states must show by more than colour
    /// (`differentiatesWithoutColor`): an exclamation mark, as the edge of an invalid field differs from a focused
    /// one's only in colour; nil otherwise. VoiceOver skips it: the app's words near the field say why it's invalid.
    static func symbol(isInvalid: Bool, differentiatesWithoutColor: Bool) -> String? {
        isInvalid && differentiatesWithoutColor ? "exclamationmark.circle.fill" : nil
    }
}
