import SwiftUI

/// Words beside a field's typed digits that aren't typed: a currency's symbol, the percent sign or a unit beside a
/// value, or a fixed calling code before a phone number. The one owner of how they look.
///
/// They're drawn in the look the ``FormFieldTokens`` give them: by default the digits' size, the body's, in the
/// quieter text colour; and in the theme's disabled colour while the field is disabled, as its other words are. They
/// take the size they need on one line, so they never wrap or shorten to an ellipsis however narrow the field, and so
/// they have one baseline: in a row aligned on `.firstTextBaseline` they sit on the digits' first baseline, whatever
/// their role's size. VoiceOver skips them, since the field's own reading names the unit or the code.
///
/// ```swift
/// HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
///     FieldAffix(Text(verbatim: symbol))
///     TextField(text: $typed) { label }
/// }
/// ```
///
/// It only draws, and writes nothing to the log.
///
/// - Made of: `Text` in the tokens' affix look.
/// - Used by: ``FormField``'s value form, ``PhoneField``'s fixed code, and a field that shows a symbol, a unit or a
///   fixed code beside its digits.
struct FieldAffix: View {
    private let words: Text

    /// The words beside the digits, such as "₹", "%", "sq ft" or "+91", as the locale writes them beside a number.
    init(_ words: Text) {
        self.words = words
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    /// The words beside the digits.
    var body: some View {
        let look = theme.components.formField.resolvedAffixLook
        // Coloured here in every state, so turning disabled recolours the words in place.
        var sized = look
        sized.coloring = .inherited
        return words
            .textLook(sized)
            .foregroundStyle(orInherited: Self.colour(of: look, isEnabled: isEnabled, in: theme.palette))
            .fixedSize()
            .viewAccessibility(.hidden)
    }

    /// The colour of the words in `look` where the field `isEnabled`: the look's own, or the theme's disabled colour
    /// while the field is disabled.
    static func colour<Value>(of look: TextLook, isEnabled: Bool, in palette: Palette<Value>) -> Value? {
        isEnabled ? look.color(in: palette) : SurfaceContent.disabled.text(in: palette)
    }
}
