import SwiftUI

extension View {
    /// Sets text's font to the theme's for `style`, and only its font: the brand's family or design, sized by Dynamic
    /// Type.
    ///
    /// For text in the palette's colours, use `textRole(_:)`, which sets the font and the colour together and is the
    /// kit's one owner of how text looks. Use this only for text whose colour comes from elsewhere: words over a photo
    /// with `legibilityScrim(edge:)`, or on a surface or in a control that colours its content, such as a card that's a
    /// button, whose disabled look fades its words. With the system font, `.font(.headline)` already takes the brand's
    /// design from the root; this modifier also covers a custom font family. Text that sets its own font keeps it. It
    /// only draws, and writes nothing to the log.
    ///
    /// ```swift
    /// Text(profile.name)
    ///     .textStyle(.title2)          // white, on the scrim over a photo
    ///     .legibilityScrim(edge: .bottom)
    /// ```
    ///
    /// - Made of: the theme's font for the style.
    /// - Used by: ``Icon``, ``IconTile``, ``ParticipantTile``, ``ProfileTile``, and an app's words over photos and on
    ///   surfaces that colour them.
    public func textStyle(_ style: Font.TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: Font.TextStyle

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.font(theme.typography.font(style))
    }
}
