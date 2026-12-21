import NamusKitCore
import SwiftUI

extension FormField {
    /// One option a form field's menu offers, such as a reason to send an order back.
    public struct Option: Sendable, Identifiable {
        /// What identifies the option in the selection. The log never writes it.
        public var id: String
        /// The option's words, in the app's words: what the menu lists and the field shows once it's chosen.
        public var title: Text

        /// Creates an option.
        ///
        /// - Parameters:
        ///   - id: What identifies the option in the selection.
        ///   - title: The option's words, in the app's words.
        public init(id: String, title: Text) {
            self.id = id
            self.title = title
        }
    }

    /// Creates a form field that chooses one of `options` from a menu, labelled by a localized string from the app's
    /// main bundle, as `FormField("Reason", selection: $reason, options: reasons, placeholder: "Select a reason")`.
    public init(
        _ labelKey: LocalizedStringKey,
        selection: Binding<String?>,
        options: [Option],
        placeholder: LocalizedStringKey,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false
    ) {
        self.init(
            Text(labelKey),
            selection: selection,
            options: options,
            placeholder: Text(placeholder),
            help: help,
            error: error,
            isRequired: isRequired
        )
    }

    /// Creates a form field that chooses one of `options` from a menu, labelled by a `Text` you have formatted.
    ///
    /// In place of the input, a button the shape of a field shows the chosen option's words, or, until one is chosen,
    /// the placeholder in the secondary role, and opens the system's menu of the options, the chosen one checked. The
    /// label, the required mark, the help and the error sit around it as they do around typed input. VoiceOver reads
    /// the label, "required" where it is, then the choice or the placeholder, and the error after it; Voice Control
    /// answers to the label. It writes each option a person chooses to the log, at info, by its place from 0, under
    /// "ui.form-field", never its words or identifier. Disable it as you would any control, with `disabled(_:)`: the
    /// choice or the placeholder and the chevron then draw in the theme's disabled colour, and the menu doesn't open.
    ///
    /// - Parameters:
    ///   - label: What the field chooses, such as "Reason", above it.
    ///   - selection: The identifier of the chosen option; nil until one is chosen.
    ///   - options: The options, as the menu lists them.
    ///   - placeholder: What the field shows until an option is chosen, such as "Select a reason".
    ///   - help: How to choose, under the field while there's no error; none by default.
    ///   - error: Why the choice can't be used, such as none chosen, under the field and as its hint; nil while it's
    ///     fine.
    ///   - isRequired: Whether an option must be chosen: its label is marked, and VoiceOver says "required".
    public init(
        _ label: Text,
        selection: Binding<String?>,
        options: [Option],
        placeholder: Text,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        isRequired: Bool = false
    ) {
        self.init(
            label,
            text: .constant(""),
            prompt: nil,
            help: help,
            error: error,
            limit: nil,
            isRequired: isRequired,
            isSecure: false,
            axis: .horizontal,
            menu: FormFieldMenu(selection: selection, options: options, placeholder: placeholder)
        )
    }
}

/// What a form field's menu chooses from: the app's selection, its options and its placeholder.
struct FormFieldMenu {
    /// The identifier of the chosen option; nil until one is chosen.
    let selection: Binding<String?>
    /// The options, as the menu lists them.
    let options: [FormField.Option]
    /// What the field shows until an option is chosen.
    let placeholder: Text
}

/// A form field's menu: a button the shape of a field, showing the choice or the placeholder, which opens the
/// system's menu of the options, the chosen one checked; one element to VoiceOver, read as the field.
struct FormFieldMenuButton: View {
    let menu: FormFieldMenu
    let label: Text
    let isRequired: Bool
    let error: ValidationMessage?

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let chosen = FormFieldLook.chosen(menu.selection.wrappedValue, in: menu.options)
        let shown = chosen ?? menu.placeholder
        Menu {
            Picker(selection: choice) {
                ForEach(menu.options) { option in
                    option.title
                        .tag(Optional(option.id))
                }
            } label: {
                label
            }
            .pickerStyle(.inline)
        } label: {
            FormFieldMenuLabel(shown: shown, isChosen: chosen != nil, isInvalid: error != nil)
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.shape(for: .field)))
        .viewAccessibility(
            FormFieldLook.menuAccessibility(label: label, isRequired: isRequired, shown: shown, error: error)
        )
    }

    /// The selection, writing each option a person chooses to the log, by its place.
    private var choice: Binding<String?> {
        let selection = menu.selection
        let options = menu.options
        let events = FormFieldEvents(log: log)
        return Binding {
            selection.wrappedValue
        } set: { id in
            FormFieldLook.choose(id, selection: selection, options: options, events: events)
        }
    }
}

/// What a form field's menu button shows, the shape of a field: the choice or the placeholder, `shown`, the error's
/// symbol where it's invalid and differentiating without colour, and a chevron. Disabled, the words and the chevron
/// take the theme's disabled colour, so it doesn't look like it opens.
struct FormFieldMenuLabel: View {
    let shown: Text
    let isChosen: Bool
    let isInvalid: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let content = SurfaceContent(role: nil, isEnabled: isEnabled)
        let symbol = FieldLook.symbol(
            isInvalid: isInvalid,
            differentiatesWithoutColor: theme.differentiatesWithoutColor
        )
        HStack(spacing: theme.spacing.small) {
            // Coloured here in every state, so turning disabled recolours the words and the chevron in place.
            shown
                .textLook(TextLook(FormFieldLook.menuRole(isChosen: isChosen), coloring: .inherited))
                .foregroundStyle(orInherited: FormFieldLook.menuTextColour(
                    isChosen: isChosen,
                    content: content,
                    in: theme.palette
                ))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let symbol {
                Icon(systemImage: symbol, coloring: .danger)
            }
            Icon(systemImage: FormFieldLook.menuSymbol, coloring: .inherited)
                .foregroundStyle(orInherited: FormFieldLook.menuSymbolColour(content: content, in: theme.palette))
        }
        .textMarkRoom()
        .fieldLayout(isFocused: false, isInvalid: isInvalid)
    }
}

extension FormFieldLook {
    /// The symbol at the trailing end of a menu field, which says it opens a menu of options.
    static let menuSymbol = "chevron.up.chevron.down"

    /// The words of the option of `options` with the identifier `id`; nil while none is chosen, or the menu no
    /// longer holds the one chosen.
    static func chosen(_ id: String?, in options: [FormField.Option]) -> Text? {
        id.flatMap { id in options.first { $0.id == id }?.title }
    }

    /// The role of what a menu field shows: the body's for a choice, the secondary role for the placeholder.
    static func menuRole(isChosen: Bool) -> TextRole {
        isChosen ? .body : .secondary
    }

    /// The colour of what a menu field shows, as its `content` is: its role's, the body's for a choice and the
    /// secondary role's for the placeholder, or the theme's disabled colour while the field is disabled.
    static func menuTextColour<Value>(isChosen: Bool, content: SurfaceContent, in palette: Palette<Value>) -> Value {
        guard content != .disabled, let colour = TextLook(menuRole(isChosen: isChosen)).color(in: palette) else {
            return content.text(in: palette)
        }
        return colour
    }

    /// The colour of a menu field's chevron, as its `content` is: the marks' colour, or the theme's disabled colour
    /// while the field is disabled.
    static func menuSymbolColour<Value>(content: SurfaceContent, in palette: Palette<Value>) -> Value {
        content == .disabled ? content.text(in: palette) : palette.icon
    }

    /// What VoiceOver hears of a menu field: its label, with "required" after it where it is; what it `shown`, the
    /// choice or the placeholder, as its value; the error as its hint. Voice Control answers to the label.
    static func menuAccessibility(
        label: Text,
        isRequired: Bool,
        shown: Text,
        error: ValidationMessage?
    ) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(isRequired ? required(label) : label)),
            value: .given(shown),
            hint: error.map { .given($0.text) },
            inputLabels: [.given(label)]
        )
    }

    /// What choosing the option `id` does: sets `selection`, and writes the option's place in `options` to `events`
    /// where it differs from the one chosen.
    @MainActor
    static func choose(
        _ id: String?,
        selection: Binding<String?>,
        options: [FormField.Option],
        events: FormFieldEvents
    ) {
        if id != selection.wrappedValue, let index = options.firstIndex(where: { $0.id == id }) {
            events.chosen(index: index)
        }
        selection.wrappedValue = id
    }
}
