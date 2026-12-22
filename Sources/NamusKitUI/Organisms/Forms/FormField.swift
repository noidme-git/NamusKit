import NamusKitCore
import SwiftUI

/// One labelled input, with help under it, an error tied to it, a counter and a required mark: a name, an email, a
/// password, or several lines for "About me".
///
/// ```swift
/// FormField("Name", text: $profile.name, limit: 50, isRequired: true)
/// FormField(
///     "Email",
///     text: $email,
///     help: Text("We'll send a code to check it."),
///     error: emailIsValid ? nil : ValidationMessage("Enter an email address like name@example.com", reason: .format)
/// )
/// FormField("Password", text: $password, isSecure: true)
/// FormField("About me", text: $about, limit: 500, axis: .vertical)
/// FormField("Reason", selection: $reason, options: reasons, placeholder: "Select a reason", isRequired: true)
/// ```
///
/// The label sits above the input, in the label role, with a mark after it when the field is required; the input is
/// drawn as the kit's other fields are, on the theme's ``SurfaceRole/field`` surface, with an accent edge while it has
/// focus and a danger edge while it has an error or is over its limit. Under it, the error, with its symbol, in the
/// danger tone, or else the help, in the help role, and, given a limit, a counter such as "12/50", in danger once it's
/// over. At accessibility text sizes the counter goes under the help, so neither is squeezed. A secure field has a
/// button that shows and hides what's typed, keeping the input's focus and the keyboard as it does. A field on the
/// vertical axis grows from three lines as the words do. A field given options in place of text chooses one from the
/// system's menu, in a button the shape of a field, which shows the choice, or the app's placeholder in the secondary
/// role until one is chosen. The roles and space come from the ``FormFieldTokens``.
///
/// VoiceOver reads the input by its label, with "required" after it when it is, its value as the system reads it, and
/// the error as its hint; then the error or help, and the counter as "38 characters left" or "2 characters over the
/// limit". Voice Control answers to the label. When an error appears, VoiceOver hears it: it speaks a message given as
/// a string or a resource, and moves to one given as a `LocalizedStringKey` or a `Text`, whose words the kit can't
/// read back. The show and hide button is the kit's ``IconButton``, named "Show password" or "Hide password". To move
/// on with Return, give each field `.focused(_:equals:)` and `.onSubmit(_:)`, as you would a text field. A menu field
/// reads as one button: its label, "required" where it is, then the choice or the placeholder, and the error after.
///
/// It writes to the log under "ui.form-field": at debug as it gains and loses focus, as it turns valid again and as it
/// comes back within its limit; at warning as an error appears or changes, with its reason, and as it goes over its
/// limit or shows up over it; at info each tap on show or hide, and each option a person chooses from a menu, by its
/// place. Never the label, what's typed, its length, an option or the error's words.
///
/// Don't use it for a phone number, which takes a ``PhoneField``, or for a search, which takes a search field. Don't
/// put the help in the prompt: the prompt goes as soon as someone types.
///
/// - Made of: the label in a text role, a text field or a secure field in the kit's field layout, or a system `Menu`
///   in a button laid out as a field, an ``IconButton``
///   to show or hide it, an error in ``CaptionLabelStyle`` with an ``Icon``, the help in a text role, and a counter.
/// - Used by: ``ReportForm``'s details, ``AddressForm``'s typed parts and region, ``ReviewComposer``'s title and
///   words, and an app's sign-up, profile, address and report forms.
public struct FormField: View {
    private let label: Text
    private let text: Binding<String>
    private let prompt: Text?
    private let help: Text?
    private let error: ValidationMessage?
    private let limit: Int?
    private let isRequired: Bool
    private let isSecure: Bool
    private let axis: Axis
    private let menu: FormFieldMenu?

    /// Creates a form field labelled by a localized string from the app's main bundle.
    public init(
        _ labelKey: LocalizedStringKey,
        text: Binding<String>,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        limit: Int? = nil,
        isRequired: Bool = false,
        isSecure: Bool = false,
        axis: Axis = .horizontal
    ) {
        self.init(
            Text(labelKey),
            text: text,
            prompt: prompt,
            help: help,
            error: error,
            limit: limit,
            isRequired: isRequired,
            isSecure: isSecure,
            axis: axis
        )
    }

    /// Creates a form field labelled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ labelResource: LocalizedStringResource,
        text: Binding<String>,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        limit: Int? = nil,
        isRequired: Bool = false,
        isSecure: Bool = false,
        axis: Axis = .horizontal
    ) {
        self.init(
            Text(labelResource),
            text: text,
            prompt: prompt,
            help: help,
            error: error,
            limit: limit,
            isRequired: isRequired,
            isSecure: isSecure,
            axis: axis
        )
    }

    /// Creates a form field labelled by a string shown as it is.
    @_disfavoredOverload
    public init<Label: StringProtocol>(
        _ label: Label,
        text: Binding<String>,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        limit: Int? = nil,
        isRequired: Bool = false,
        isSecure: Bool = false,
        axis: Axis = .horizontal
    ) {
        self.init(
            Text(label),
            text: text,
            prompt: prompt,
            help: help,
            error: error,
            limit: limit,
            isRequired: isRequired,
            isSecure: isSecure,
            axis: axis
        )
    }

    /// Creates a form field labelled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - label: What the field takes, such as "Name", above it.
    ///   - text: What's typed.
    ///   - prompt: An example shown in the empty input, such as "name@example.com"; none by default.
    ///   - help: How to fill it in, under the input while there's no error; none by default.
    ///   - error: Why what's typed can't be used, under the input and as its hint; nil while it's fine.
    ///   - limit: The most characters it takes, shown as a counter; none by default.
    ///   - isRequired: Whether the field must be filled in: its label is marked, and VoiceOver says "required".
    ///   - isSecure: Whether what's typed is hidden, as a password is, with a button to show it; `false` by default.
    ///   - axis: The axis the words run along: horizontal for one line, vertical for several. A secure field keeps to
    ///     one line.
    public init(
        _ label: Text,
        text: Binding<String>,
        prompt: Text? = nil,
        help: Text? = nil,
        error: ValidationMessage? = nil,
        limit: Int? = nil,
        isRequired: Bool = false,
        isSecure: Bool = false,
        axis: Axis = .horizontal
    ) {
        self.init(
            label,
            text: text,
            prompt: prompt,
            help: help,
            error: error,
            limit: limit,
            isRequired: isRequired,
            isSecure: isSecure,
            axis: axis,
            menu: nil
        )
    }

    /// Creates a form field that takes what's typed into `text`, or, given a `menu`, chooses from it.
    init(
        _ label: Text,
        text: Binding<String>,
        prompt: Text?,
        help: Text?,
        error: ValidationMessage?,
        limit: Int?,
        isRequired: Bool,
        isSecure: Bool,
        axis: Axis,
        menu: FormFieldMenu?
    ) {
        self.label = label
        self.text = text
        self.prompt = prompt
        self.help = help
        self.error = error
        self.limit = limit
        self.isRequired = isRequired
        self.isSecure = isSecure
        self.axis = axis
        self.menu = menu
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var focus: FormFieldInput?
    @State private var isRevealed = false
    @AccessibilityFocusState private var isReadingError: Bool

    /// The field.
    public var body: some View {
        let tokens = theme.components.formField
        let isFocused = focus != nil
        let count = text.wrappedValue.count
        let isOverLimit = FormFieldLook.isOverLimit(count: count, limit: limit)
        let isInvalid = error != nil || isOverLimit
        let symbol = FieldLook.symbol(
            isInvalid: isInvalid,
            differentiatesWithoutColor: theme.differentiatesWithoutColor
        )
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            FormFieldLabel(label: label, isRequired: isRequired, role: tokens.resolvedLabelTextRole)
            if let menu {
                FormFieldMenuButton(menu: menu, label: label, isRequired: isRequired, error: error)
            } else {
                textInput(isFocused: isFocused, isInvalid: isInvalid, symbol: symbol)
            }
            FormFieldFooter(
                help: help,
                error: error,
                count: count,
                limit: limit,
                helpRole: tokens.resolvedHelpTextRole,
                isReadingError: $isReadingError
            )
        }
        .onChange(of: focus != nil) { _, isFocused in
            FieldEvents(log: log, category: FormFieldEvents.category).focusChanged(isFocused: isFocused)
        }
        .onChange(of: error?.reason, initial: true) { previous, reason in
            FieldEvents(log: log, category: FormFieldEvents.category).validationChanged(from: previous, to: reason)
            guard let error, FormFieldLook.announces(from: previous, to: reason) else { return }
            FormFieldLook.announce(error, locale: locale, announcer: announcer) {
                isReadingError = true
            }
        }
        .onChange(of: isOverLimit, initial: true) { wasOverLimit, isOverLimit in
            FormFieldEvents(log: log).limitChanged(from: wasOverLimit, to: isOverLimit)
        }
    }

    /// The typed input in the field's layout: show and hide where it's secure, and the error's symbol where the
    /// theme marks an error with more than colour.
    private func textInput(isFocused: Bool, isInvalid: Bool, symbol: String?) -> some View {
        HStack(alignment: axis == .vertical ? .firstTextBaseline : .center, spacing: theme.spacing.small) {
            input
                .textFieldStyle(.plain)
            if isSecure {
                IconButton(
                    title: Text(FormFieldLook.revealName(isRevealed: isRevealed)),
                    systemImage: FormFieldLook.revealSymbol(isRevealed: isRevealed),
                    style: .borderless,
                    role: nil
                ) {
                    FormFieldLook.toggleReveal($isRevealed, events: FormFieldEvents(log: log))
                    focus = FormFieldLook.focus(after: focus, isRevealed: isRevealed)
                }
                .controlSize(.small)
            }
            if let symbol {
                Icon(systemImage: symbol, coloring: .danger)
            }
        }
        .fieldLayout(isFocused: isFocused, isInvalid: isInvalid)
    }

    /// The input: a secure field and a text field kept side by side, one shown, so show and hide moves the focus from
    /// one to the other and the keyboard stays; a text field that grows from three lines on the vertical axis; or a
    /// text field of one line.
    @ViewBuilder private var input: some View {
        let prompt = FormFieldLook.prompt(prompt)
        if isSecure {
            ZStack(alignment: .leading) {
                field(.hidden) { SecureField(text: text, prompt: prompt) { label } }
                field(.shown) { TextField(text: text, prompt: prompt) { label } }
            }
        } else if axis == .vertical {
            field(.shown) {
                TextField(text: text, prompt: prompt, axis: .vertical) { label }
                    .lineLimit(FormFieldLook.minimumLines...)
            }
        } else {
            field(.shown) { TextField(text: text, prompt: prompt) { label } }
        }
    }

    /// One of the inputs, as `kind`: focused through the field's focus, and, while show and hide hasn't chosen it, out
    /// of sight, taps, focus and VoiceOver's reach.
    private func field(_ kind: FormFieldInput, @ViewBuilder input: () -> some View) -> some View {
        let isShown = FormFieldLook.input(isRevealed: isRevealed || !isSecure) == kind
        return input()
            .focused($focus, equals: kind)
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .disabled(!isShown)
            .viewAccessibility(
                isShown
                    ? FormFieldLook.inputAccessibility(label: label, isRequired: isRequired, error: error)
                    : .hidden
            )
    }
}

/// A form field's label, with its required mark: skipped by VoiceOver, which reads both with the input.
///
/// - Used by: ``FormField``, and, through ``LabelledInput``, ``AddressForm`` and ``ReviewComposer`` for their
///   inputs that aren't typed in, and ``BidPanel`` for its amount.
struct FormFieldLabel: View {
    let label: Text
    let isRequired: Bool
    let role: TextRole

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
            label
                .textRole(role)
                .fixedSize(horizontal: false, vertical: true)
            if isRequired {
                Text(verbatim: FormFieldLook.requiredMark)
                    .textRole(.danger)
            }
        }
        .textMarkRoom()
        .viewAccessibility(.hidden)
    }
}

/// What's under a form field's input: its error or help, and its counter.
///
/// - Used by: ``FormField``, and, through ``LabelledInput``, ``AddressForm`` and ``ReviewComposer`` for their
///   inputs that aren't typed in, and ``BidPanel`` for its amount.
struct FormFieldFooter: View {
    let help: Text?
    let error: ValidationMessage?
    let count: Int
    let limit: Int?
    let helpRole: TextRole
    let isReadingError: AccessibilityFocusState<Bool>.Binding

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if error != nil || help != nil || limit != nil {
            let layout = theme.sideBySideLayout(
                alignment: .firstTextBaseline,
                spacing: theme.spacing.small,
                stackedSpacing: theme.spacing.xxSmall
            )
            layout {
                Group {
                    if let error {
                        Label {
                            error.text
                        } icon: {
                            Icon(systemImage: FormFieldLook.errorSymbol)
                        }
                        .labelStyle(CaptionLabelStyle(tone: .danger))
                        .accessibilityFocused(isReadingError)
                    } else if let help {
                        help
                            .textRole(helpRole)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let limit {
                    Text(FormFieldLook.counter(count: count, limit: limit))
                        .textRole(FormFieldLook.isOverLimit(count: count, limit: limit) ? .danger : helpRole)
                        .monospacedDigit()
                        .viewAccessibility(FormFieldLook.counterAccessibility(count: count, limit: limit))
                }
            }
            .textMarkRoom()
        }
    }
}

#Preview("Form field") {
    ThemesPreview {
        VStack {
            FormField(String("Name"), text: .constant("Asha"), limit: 50, isRequired: true)
            FormField(
                String("Email"),
                text: .constant("asha@"),
                help: Text(verbatim: "We'll send a code to check it."),
                error: ValidationMessage(String("Enter an email address like name@example.com"), reason: .format)
            )
            FormField(String("Password"), text: .constant("secret"), isSecure: true)
            FormField(String("About me"), text: .constant(""), limit: 500, axis: .vertical)
        }
        .frame(width: 300)
    }
}
