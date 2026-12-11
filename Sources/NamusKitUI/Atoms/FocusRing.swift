import SwiftUI

extension View {
    /// Draws the theme's focus ring around this control, in `shape`, while `isFocused`: an edge as wide as the theme's
    /// emphasized edge, in its focus tone's text colour, which reads on every surface, in place of the system's own
    /// focus effect. Every kit control people can reach with a keyboard (the kit's button styles, icon buttons, toggle
    /// styles and card buttons) shows its focus through it, so Full Keyboard Access and a hardware keyboard always
    /// show where focus is, in every theme.
    ///
    /// A control passes its focus as the system's `isFocused` gives it, read where the control's style draws it. The
    /// system's focus effect is turned off only while that focus is `true`, so the ring takes its place: should a
    /// platform not pass the focus to the style, the ring never draws and the system's effect stays, and a keyboard
    /// user still sees where focus is. Off screen, where the tests draw, nothing takes keyboard focus: a preview or a
    /// test forces it on for every enabled control below (``ForcedAccessibility/keyboardFocus``), and the ring draws as
    /// it does with the system's focus.
    func focusRing(isFocused: Bool, in shape: some InsettableShape) -> some View {
        modifier(FocusRingModifier(isFocused: isFocused, shape: shape))
    }
}

/// The ring, drawn over the control without changing its size, and the system's focus effect turned off while the
/// theme's ring takes its place.
private struct FocusRingModifier<Outline: InsettableShape>: ViewModifier {
    let isFocused: Bool
    let shape: Outline

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.forcedAccessibility) private var forced
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        let showsRing = FocusRingLook.isShown(isFocused: isFocused, forced: forced, isEnabled: isEnabled)
        return content
            .overlay {
                shape.strokeBorder(
                    showsRing ? FocusRingLook.color(in: theme.palette, borders: theme.borders) : .clear,
                    lineWidth: FocusRingLook.width(theme.borders).points(displayScale: displayScale)
                )
            }
            .focusEffectDisabled(FocusRingLook.replacesSystemEffect(isFocused: showsRing))
    }
}

/// What a focus ring draws, from any palette: the view reads it from a `Palette<Color>`, and the tests check it on a
/// `Palette<SRGBColor>`.
enum FocusRingLook {
    /// The ring's colour: the text colour of the theme's focus tone, as a focused field's edge is.
    static func color<Value>(in palette: Palette<Value>, borders: Theme.Borders) -> Value {
        palette[borders.focusTone].text
    }

    /// Whether the ring shows: while the control has the system's focus, or while a preview or a test forces keyboard
    /// focus on and the control could take it, being enabled.
    static func isShown(isFocused: Bool, forced: ForcedAccessibility, isEnabled: Bool) -> Bool {
        isFocused || isEnabled && forced.contains(.keyboardFocus)
    }

    /// Whether the theme's ring replaces the system's focus effect: only while the control knows it's focused and
    /// draws the ring, so a control that's never told keeps the system's effect.
    static func replacesSystemEffect(isFocused: Bool) -> Bool {
        isFocused
    }

    /// The ring's width: the theme's emphasized edge, never less than a point.
    static func width(_ borders: Theme.Borders) -> Theme.BorderWidth {
        max(borders.emphasized, .thin)
    }
}
