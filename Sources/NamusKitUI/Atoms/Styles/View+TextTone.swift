import SwiftUI

extension View {
    /// Draws the words below in `tone`'s text colour, whatever their role: a status line as a headline in success, or a
    /// delay in warning.
    ///
    /// It takes the place of the theme's main and quieter text colours, so it works on either side of a role, and on
    /// every line below it. Words with a tone of their own keep it, as the danger role does, and so do a control's
    /// labels, whose colour is the one that reads on their fill. Under Increase Contrast the words take the tone's
    /// stronger colour. The modifier only draws, and writes nothing to the log.
    ///
    /// ```swift
    /// Text(status).textRole(.headline).textTone(.success)
    /// ```
    ///
    /// The app picks the tone for its own states, and its words say what the colour means, so the line reads the same
    /// to someone who can't tell the colours apart; VoiceOver reads the words alone. An icon beside them takes the same
    /// tone through its own colouring: `Icon(systemImage: "checkmark", coloring: .tone(.success))`.
    ///
    /// - Made of: the palette's text colour for the tone, which the theme's text looks below take in place of their
    ///   own.
    /// - Used by: an app's status lines.
    public func textTone(_ tone: Tone) -> some View {
        modifier(TextToneModifier(tone: tone))
    }
}

extension EnvironmentValues {
    /// The tone a ``SwiftUI/View/textTone(_:)`` above asks the text below to take, which every text look reads; nil
    /// for none.
    @Entry var textTone: Tone?
}

/// Colours the words below in the tone: plain words directly, and the kit's text looks through the environment, as a
/// look's own colour would otherwise win over the one around it.
private struct TextToneModifier: ViewModifier {
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .foregroundStyle(theme.palette[tone].text)
            .environment(\.textTone, tone)
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            ForEach(Tone.allCases, id: \.self) { tone in
                Text(verbatim: "\(tone)").textRole(.headline).textTone(tone)
            }
        }
    }
}
