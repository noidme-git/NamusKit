import Accessibility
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
/// ```
///
/// The label sits above the input, in the label role, with a mark after it when the field is required; the input is
/// drawn as the kit's other fields are, on the theme's ``SurfaceRole/field`` surface, with an accent edge while it has
/// focus and a danger edge while it has an error or is over its limit. Under it, the error, with its symbol, in the
/// danger tone, or else the help, in the help role, and, given a limit, a counter such as "12/50", in danger once it's
/// over. At accessibility text sizes the counter goes under the help, so neither is squeezed. A secure field has a
/// button that shows and hides what's typed. A field on the vertical axis grows from three lines as the words do. The
/// roles and space come from the ``FormFieldTokens``.
///
/// VoiceOver reads the input by its label, with "required" after it when it is, its value as the system reads it, and
/// the error as its hint; then the error or help, and the counter as "38 characters left" or "2 characters over the
/// limit". Voice Control answers to the label. When an error appears, VoiceOver hears it: it speaks a message given as
/// a string or a resource, and moves to one given as a `LocalizedStringKey` or a `Text`, whose words the kit can't
/// read back. The show and hide button is the kit's ``IconButton``, named "Show password" or "Hide password". To move
/// on with Return, give each field `.focused(_:equals:)` and `.onSubmit(_:)`, as you would a text field.
///
/// It writes to the log under "ui.form-field": at debug as it gains and loses focus, as it turns valid again, as it
/// comes back within its limit and as it announces an error; at warning as an error appears or changes, with its
/// reason, and as it goes over its limit; at info each tap on show or hide. Never the label, what's typed, its length
/// or the error's words.
///
/// Don't use it for a phone number, which takes a ``PhoneField``, or for a search, which takes a search field. Don't
/// put the help in the prompt: the prompt goes as soon as someone types.
///
/// - Made of: the label in a text role, a text field or a secure field in the kit's field layout, an ``IconButton``
///   to show or hide it, an error in ``CaptionLabelStyle`` with an ``Icon``, the help in a text role, and a counter.
/// - Used by: an app's sign-up, profile, address and report forms.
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
        self.label = label
        self.text = text
        self.prompt = prompt
        self.help = help
        self.error = error
        self.limit = limit
        self.isRequired = isRequired
        self.isSecure = isSecure
        self.axis = axis
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool
    @State private var isRevealed = false
    @AccessibilityFocusState private var isReadingError: Bool

    /// The field.
    public var body: some View {
        let tokens = theme.components.formField
        let count = text.wrappedValue.count
        let isOverLimit = FormFieldLook.isOverLimit(count: count, limit: limit)
        let isInvalid = error != nil || isOverLimit
        let symbol = FieldLook.symbol(isInvalid: isInvalid, differentiatesWithoutColor: theme.differentiatesWithoutColor)
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            FormFieldLabel(label: label, isRequired: isRequired, role: tokens.resolvedLabelTextRole)
            HStack(alignment: axis == .vertical ? .firstTextBaseline : .center, spacing: theme.spacing.small) {
                input
                    .textFieldStyle(.plain)
                    .focused($isFocused)
                    .viewAccessibility(
                        FormFieldLook.inputAccessibility(label: label, isRequired: isRequired, error: error)
                    )
                if isSecure {
                    IconButton(
                        title: Text(FormFieldLook.revealName(isRevealed: isRevealed)),
                        systemImage: FormFieldLook.revealSymbol(isRevealed: isRevealed),
                        style: .borderless,
                        role: nil
                    ) {
                        FormFieldLook.toggleReveal($isRevealed, events: FormFieldEvents(log: log))
                    }
                    .controlSize(.small)
                }
                if let symbol {
                    Icon(systemImage: symbol, coloring: .danger)
                }
            }
            .fieldLayout(isFocused: isFocused, isInvalid: isInvalid)
            FormFieldFooter(
                help: help,
                error: error,
                count: count,
                limit: limit,
                helpRole: tokens.resolvedHelpTextRole,
                isReadingError: $isReadingError
            )
        }
        .onChange(of: isFocused) { _, isFocused in
            FieldEvents(log: log, category: FormFieldEvents.category).focusChanged(isFocused: isFocused)
        }
        .onChange(of: error?.reason, initial: true) { previous, reason in
            FieldEvents(log: log, category: FormFieldEvents.category).validationChanged(from: previous, to: reason)
            guard let error, FormFieldLook.announces(from: previous, to: reason) else { return }
            FormFieldLook.announce(error, events: FormFieldEvents(log: log), locale: locale) {
                isReadingError = true
            }
        }
        .onChange(of: isOverLimit) { _, isOverLimit in
            FormFieldEvents(log: log).limitChanged(isOver: isOverLimit)
        }
    }

    /// The input: a secure field while it's hidden, a text field that grows from three lines on the vertical axis, or
    /// a text field of one line.
    @ViewBuilder private var input: some View {
        if isSecure && !isRevealed {
            SecureField(text: text, prompt: prompt) { label }
        } else if axis == .vertical && !isSecure {
            TextField(text: text, prompt: prompt, axis: .vertical) { label }
                .lineLimit(FormFieldLook.minimumLines...)
        } else {
            TextField(text: text, prompt: prompt) { label }
        }
    }
}

/// A form field's label, with its required mark: skipped by VoiceOver, which reads both with the input.
private struct FormFieldLabel: View {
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
private struct FormFieldFooter: View {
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

/// A form field's words and symbols, what VoiceOver hears of it, and what its button and errors do.
enum FormFieldLook {
    /// The fewest lines a field on the vertical axis shows.
    static let minimumLines = 3
    /// The mark after a required field's label.
    static let requiredMark = "*"
    /// The symbol before an error.
    static let errorSymbol = "exclamationmark.circle.fill"

    /// Whether `count` characters are more than `limit`; never without one.
    static func isOverLimit(count: Int, limit: Int?) -> Bool {
        limit.map { count > $0 } ?? false
    }

    /// What VoiceOver hears of the input: its label, with "required" after it where it is, and the error as its hint;
    /// Voice Control answers to the label.
    static func inputAccessibility(label: Text, isRequired: Bool, error: ValidationMessage?) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(isRequired ? required(label) : label)),
            hint: error.map { .given($0.text) },
            inputLabels: [.given(label)]
        )
    }

    /// "Name, required": a required field's label as VoiceOver reads it.
    static func required(_ label: Text) -> Text {
        Text(
            "\(label), required",
            bundle: #bundle,
            comment: "How VoiceOver reads the name of a form field that must be filled in, such as Name, required."
        )
    }

    /// "12/50": the characters typed and the most the field takes.
    static func counter(count: Int, limit: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count)/\(limit)",
            bundle: #bundle,
            comment: "A counter under a text field: the characters typed, then the most it takes, such as 12/50."
        )
    }

    /// What VoiceOver hears of the counter: "38 characters left", or "2 characters over the limit".
    static func counterAccessibility(count: Int, limit: Int) -> ViewAccessibility {
        .reading(.kit(counterWords(count: count, limit: limit)))
    }

    /// "38 characters left" or "2 characters over the limit", in the language's form for the number.
    static func counterWords(count: Int, limit: Int) -> LocalizedStringResource {
        if count > limit {
            return LocalizedStringResource(
                "\(count - limit) characters over the limit",
                bundle: #bundle,
                comment: """
                    What VoiceOver reads for a text field's counter once too much is typed, such as 2 characters over \
                    the limit. The one form is for a single character.
                    """
            )
        }
        return LocalizedStringResource(
            "\(limit - count) characters left",
            bundle: #bundle,
            comment: """
                What VoiceOver reads for a text field's counter: how many more characters it takes, such as 38 \
                characters left. The one form is for a single character.
                """
        )
    }

    /// "Show password" or "Hide password": the name of the button that shows or hides what's typed.
    static func revealName(isRevealed: Bool) -> LocalizedStringResource {
        if isRevealed {
            return LocalizedStringResource(
                "Hide password",
                bundle: #bundle,
                comment: "The spoken name of the eye button in a password field that hides the password again."
            )
        }
        return LocalizedStringResource(
            "Show password",
            bundle: #bundle,
            comment: "The spoken name of the eye button in a password field that shows the password as it's typed."
        )
    }

    /// The show and hide button's symbol: an eye to show, a crossed-out eye to hide.
    static func revealSymbol(isRevealed: Bool) -> String {
        isRevealed ? "eye.slash" : "eye"
    }

    /// What a tap on show or hide does: writes the state it turns to, then turns it.
    static func toggleReveal(_ isRevealed: Binding<Bool>, events: FormFieldEvents) {
        events.revealToggled(isOn: !isRevealed.wrappedValue)
        isRevealed.wrappedValue.toggle()
    }

    /// Whether an error with `reason` is announced, coming after `previous`: as it appears or changes, never as the
    /// field appears with it.
    static func announces(from previous: ValidationMessage.Reason?, to reason: ValidationMessage.Reason?) -> Bool {
        reason != nil && previous != reason
    }

    /// Announces `error`: speaks its words in `locale` where the kit can read them, or else runs `moveFocus`, which
    /// moves VoiceOver to them, writing which to `events`.
    static func announce(
        _ error: ValidationMessage,
        events: FormFieldEvents,
        locale: Locale,
        announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() },
        moveFocus: () -> Void
    ) {
        if let words = error.spoken?.resolved(in: locale) {
            events.announced(spoken: true)
            announce(words)
        } else {
            events.announced(spoken: false)
            moveFocus()
        }
    }
}

/// What a form field writes to the log, under "ui.form-field": its limit, show and hide, and its announcements; its
/// focus and validity go through ``FieldEvents`` under the same category. Never what's typed, its length, the label or
/// the error's words.
struct FormFieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.form-field"

    /// Events written to `log`, under the form field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// What's typed went over the field's limit, or came back within it.
    func limitChanged(isOver: Bool) {
        if isOver {
            log.warning("overLimit")
        } else {
            log.debug("withinLimit")
        }
    }

    /// A person tapped show or hide, turning what's typed shown (`isOn`) or hidden.
    func revealToggled(isOn: Bool) {
        log.info("revealToggled isOn=\(isOn)")
    }

    /// The field announced its error: by speaking its words (`spoken`), or by moving VoiceOver to them.
    func announced(spoken: Bool) {
        log.debug("announced spoken=\(spoken)")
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
