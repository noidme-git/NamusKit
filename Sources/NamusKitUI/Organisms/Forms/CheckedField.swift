import NamusKitCore
import SwiftUI

/// A field whose value the app checks before it's used, such as a payment ID, a postal code or a referral code: the
/// label above it, the field, the app's button beside it, and the app's answer under them.
///
/// People type a value and tap the button, or press Return. Where the app's `validate` refuses the value, its reason
/// shows at once, with no check. Otherwise the app's `check` runs with the value, less spaces at either end: the button
/// gives way to a spinner, the field waits, and VoiceOver announces "In progress". The check runs to its end, even
/// where the field goes first, and the field tells its answer only while it's there. The app answers
/// ``Outcome/accepted(_:)``, with its line for what it found, such as the account holder's name or the city, or
/// ``Outcome/rejected(_:)``, with the reason. Where `check` throws, as when the network fails, the field says
/// "Couldn't do that. Try again."; where the app cancels its own check, the field waits for another, saying nothing.
/// An answer shows while the field holds the value it answers: as soon as the value changes, the field is back to
/// waiting for a check. A refusal or a failure gives the field danger's edge; a refusal of a value a person submitted,
/// by the app's rule or its check, plays the theme's warning haptic.
///
/// ```swift
/// CheckedField("Payment ID", text: $paymentID, actionTitle: Text("Verify")) { id in
///     let account = try await payments.verify(id)
///     return account.map { .accepted(Text($0.holderName)) }
///         ?? .rejected(ValidationMessage("No account has this ID", reason: .unavailable))
/// }
/// ```
///
/// - States: empty; typed; checking; accepted, with or without the app's line; rejected, by the app's rule or its
///   check; failed; edited after an answer, which is typed again.
/// - Interactions: type; the button or Return; edit.
///
/// The label sits above the field, as a ``FormField``'s does, in the ``FormFieldTokens``' label role; the field shows
/// the app's `prompt` while it's empty, or nothing. VoiceOver reads the field as a text field, by its label, then the
/// button by the app's title, with "In progress" as its value while the app checks, then the answer under them; the
/// label above is drawn only, so VoiceOver never reads it twice. An answer is told once: a refusal or failure in
/// words the kit can read back, a string literal, a string or a localized string resource, is announced; VoiceOver
/// moves to the app's line and to a refusal given as a `Text` or a `LocalizedStringKey` value. At accessibility text
/// sizes the button goes under the field. Every part starts at the leading edge, so it mirrors in right-to-left
/// languages. The label and the answer's line wrap.
///
/// It writes to the log under "ui.checked-field": at info a submit and a value the app accepts; at warning a value it
/// refuses, with the message's ``ValidationMessage/Reason`` and whether its rule or its check refused it; at error a
/// `check` that threw, with the error's summary. Never the value, the app's line or its reason's words, nor the value's
/// length.
///
/// Don't use it for a value that needs no check: that's a ``FormField``. Don't use it for an offer's code, which
/// shows the code applied with Remove: that's a ``CouponField``.
///
/// - Made of: a text field drawn by `fieldSurface(isFocused:isInvalid:)` in a ``LabelledInput``, a button in
///   ``SecondaryButtonStyle``, a spinner while it checks, the answer in ``CaptionLabelStyle`` with an ``Icon``, and
///   the theme's warning haptic for a refusal.
/// - Used by: ``DeliveryCheck``'s field, ``CouponField``'s code, ``LocationPicker``'s postal code, and an app's
///   payment, sign-up and checkout forms.
public struct CheckedField: View {
    /// What the app's check found for a value.
    public enum Outcome: Sendable {
        /// The app takes the value, with its line for what it found, such as the account holder's name or the city;
        /// nil, the default, for none, where the screen shows what the value gave in its own way.
        case accepted(Text? = nil)
        /// The app refuses the value, for the reason its message gives.
        case rejected(ValidationMessage)
    }

    private let label: Text
    private let text: Binding<String>
    private let prompt: Text?
    private let actionTitle: Text
    private let validate: (String) -> ValidationMessage?
    private let failureWords: LocalizedStringResource
    private let spacing: CGFloat?
    private let answers: CheckedFieldAnswers

    /// Creates a checked field labelled by a localized string from the app's main bundle.
    public init(
        _ labelKey: LocalizedStringKey,
        text: Binding<String>,
        prompt: Text? = nil,
        actionTitle: Text,
        validate: @escaping (String) -> ValidationMessage? = { _ in nil },
        check: @escaping @MainActor (String) async throws -> Outcome
    ) {
        self.init(
            Text(labelKey),
            text: text,
            prompt: prompt,
            actionTitle: actionTitle,
            validate: validate,
            check: check
        )
    }

    /// Creates a checked field labelled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ labelResource: LocalizedStringResource,
        text: Binding<String>,
        prompt: Text? = nil,
        actionTitle: Text,
        validate: @escaping (String) -> ValidationMessage? = { _ in nil },
        check: @escaping @MainActor (String) async throws -> Outcome
    ) {
        self.init(
            Text(labelResource),
            text: text,
            prompt: prompt,
            actionTitle: actionTitle,
            validate: validate,
            check: check
        )
    }

    /// Creates a checked field labelled by a string shown as it is.
    @_disfavoredOverload
    public init<Label: StringProtocol>(
        _ label: Label,
        text: Binding<String>,
        prompt: Text? = nil,
        actionTitle: Text,
        validate: @escaping (String) -> ValidationMessage? = { _ in nil },
        check: @escaping @MainActor (String) async throws -> Outcome
    ) {
        self.init(Text(label), text: text, prompt: prompt, actionTitle: actionTitle, validate: validate, check: check)
    }

    /// Creates a checked field labelled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - label: What the field asks for, shown above it and read by VoiceOver and Voice Control.
    ///   - text: The value typed; the app may set it, such as from a saved one.
    ///   - prompt: What the empty field shows, such as an example of the value; nothing by default.
    ///   - actionTitle: The app's word for its check, such as "Verify" or "Check".
    ///   - validate: The app's rule for a value, less spaces at either end, before any check: the message for one it
    ///     refuses, or nil for one it takes. Every value by default.
    ///   - check: Checks the value, less spaces at either end, and gives the app's answer; it throws where it can't
    ///     check, as when the network fails.
    public init(
        _ label: Text,
        text: Binding<String>,
        prompt: Text? = nil,
        actionTitle: Text,
        validate: @escaping (String) -> ValidationMessage? = { _ in nil },
        check: @escaping @MainActor (String) async throws -> Outcome
    ) {
        self.init(
            label,
            text: text,
            prompt: prompt,
            actionTitle: actionTitle,
            validate: validate,
            failureWords: KitWords.couldNotDoThat,
            spacing: nil,
            answers: .checked(check)
        )
    }

    /// Creates a checked field that says `failureWords` where its check throws, keeps `spacing` between its parts in
    /// place of the theme's small space, and takes its answers as `answers` says: for a component made of it with
    /// words, tokens and answers of its own.
    init(
        _ label: Text,
        text: Binding<String>,
        prompt: Text?,
        actionTitle: Text,
        validate: @escaping (String) -> ValidationMessage?,
        failureWords: LocalizedStringResource,
        spacing: CGFloat?,
        answers: CheckedFieldAnswers
    ) {
        self.label = label
        self.text = text
        self.prompt = prompt
        self.actionTitle = actionTitle
        self.validate = validate
        self.failureWords = failureWords
        self.spacing = spacing
        self.answers = answers
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool
    /// Where the field is: the value it checks, the last answer and the value it answers, and the counts that tell.
    @State private var progress = CheckedFieldProgress()
    /// The app's check a person started, run to its end by ``AwaitedWork``, or ended and not yet told.
    @State private var running: Task<CheckedFieldLook.Ending, Never>?
    /// Whether VoiceOver is on the answer's line, moved there to read words the kit can't read back.
    @AccessibilityFocusState private var isReadingAnswer: Bool

    /// The field.
    public var body: some View {
        let events = CheckedFieldEvents(log: log)
        LabelledInput(label, help: nil, error: nil, isRequired: false, naming: nil, count: 0, limit: nil) {
            entry(events: events)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .haptic(.warning, trigger: progress.refusals)
        .onOutcome(of: $running) { ending in
            progress.end(ending)
        }
        .onChange(of: progress.awaitingHeld) { _, value in
            // Work that went through takes the answer the app holds now, which it set while its work ran.
            guard let value else { return }
            progress.endHeld(CheckedFieldLook.heldAnswer(answers.heldRefusal, value: value, events: events))
        }
        .onChange(of: answers.heldRefusal.map(FormFieldLook.Announced.init), initial: true) { previous, current in
            // The app changes the answer it holds outside a check: shown, and told. The one the field appears with is
            // told only where it's news, as a refusal that replaces an applied code.
            guard answers.holdsAnswer, progress.checking == nil, progress.awaitingHeld == nil else { return }
            let value = CheckedFieldLook.trimmed(text.wrappedValue)
            let answer = answers.heldRefusal.map { CheckedFieldAnswer(value: value, kind: .rejected($0)) }
            progress.show(answer, tells: previous != current || answers.tellsOnAppear)
        }
        .onChange(of: progress.answers) {
            // Each answer is told once, as it comes, even the same as the last.
            guard let answer = progress.last else { return }
            isReadingAnswer = CheckedFieldLook.tell(
                answer,
                failureWords: failureWords,
                locale: locale,
                announcer: announcer
            )
        }
    }

    /// The field and its button, with the answer under them.
    private func entry(events: CheckedFieldEvents) -> some View {
        let gap = spacing ?? theme.spacing.small
        let line = theme.sideBySideLayout(spacing: gap, stackedSpacing: gap)
        let shown = progress.answer(for: text.wrappedValue)
        return VStack(alignment: .leading, spacing: gap) {
            line {
                field(isInvalid: CheckedFieldLook.isInvalid(shown), events: events)
                    .frame(maxWidth: .infinity)
                button(events: events)
            }
            if let shown, let answer = CheckedFieldLook.line(for: shown, failureWords: failureWords) {
                CheckedFieldLineView(line: answer)
                    .accessibilityFocused($isReadingAnswer)
            }
        }
    }

    /// The text field, labelled by the app's label and prompted by its prompt, which waits while the app checks.
    private func field(isInvalid: Bool, events: CheckedFieldEvents) -> some View {
        TextField(text: text, prompt: FormFieldLook.prompt(prompt)) {
            label
        }
        .focused($isFocused)
        .autocorrectionDisabled()
        .submitLabel(.done)
        .onSubmit { submit(events: events) }
        .disabled(progress.checking != nil)
        .fieldSurface(isFocused: isFocused, isInvalid: isInvalid)
    }

    /// The app's button, or a spinner in its place while the app checks.
    private func button(events: CheckedFieldEvents) -> some View {
        let isChecking = progress.checking != nil
        let accessibility = CheckedFieldLook.actionAccessibility(isChecking: isChecking)
        return Button {
            submit(events: events)
        } label: {
            ZStack {
                actionTitle
                    .opacity(isChecking ? 0 : 1)
                if isChecking {
                    ProgressView()
                }
            }
        }
        .buttonStyle(.secondary)
        .disabled(isChecking || CheckedFieldLook.trimmed(text.wrappedValue).isEmpty)
        .viewAccessibility(accessibility) { (_: CheckedFieldLook.Action) in
            submit(events: events)
        }
    }

    /// Submits the value typed: refused at once by the app's rule, or checked, where there is one and no check runs.
    /// The check runs to its end, whatever becomes of the field (``AwaitedWork/start(_:)``).
    private func submit(events: CheckedFieldEvents) {
        guard progress.checking == nil else { return }
        let start = CheckedFieldLook.submit(
            text.wrappedValue,
            validate: validate,
            events: events,
            locale: locale,
            announcer: announcer
        )
        progress.begin(start)
        guard case .checking(let value) = start else { return }
        let check = answers.check
        running = AwaitedWork.start {
            await CheckedFieldLook.run(check, value: value, events: events)
        }
    }
}

/// Where a checked field's answers come from: the app's check of each value, or the app's work on it with the answer
/// the app holds apart.
enum CheckedFieldAnswers {
    /// The app's check, which answers each value: the public field's.
    case checked(@MainActor (String) async throws -> CheckedField.Outcome)
    /// The app's `work` on each value, whose answer the app holds apart: its refusal of the value, or none. The field
    /// takes it as each piece of work ends, and shows and tells it as the app changes it outside one. The refusal the
    /// field appears with is the screen's own, shown untold, unless `tellsOnAppear`: news, as one the app set in place
    /// of what showed before the field, such as a code it had applied.
    case held(ValidationMessage?, tellsOnAppear: Bool = false, work: @MainActor (String) async throws -> Void)

    /// The check the field runs on a value: the app's outcome, or none where the app holds it.
    var check: @MainActor (String) async throws -> CheckedField.Outcome? {
        switch self {
        case .checked(let check):
            return { value in try await check(value) }
        case .held(_, _, let work):
            return { value in
                try await work(value)
                return nil
            }
        }
    }

    /// Whether the app holds the answer apart from its work.
    var holdsAnswer: Bool {
        if case .held = self { true } else { false }
    }

    /// The refusal the app holds; nil for none, or where each check answers.
    var heldRefusal: ValidationMessage? {
        if case .held(let refusal, _, _) = self { refusal } else { nil }
    }

    /// Whether the refusal the field appears with is news, told as it appears.
    var tellsOnAppear: Bool {
        if case .held(_, let tellsOnAppear, _) = self { tellsOnAppear } else { false }
    }
}

/// The line under a checked field: the app's words beside a symbol, a check in success for an acceptance, a warning in
/// danger for a refusal or failure, so it shows by more than colour. It keeps room above and below for the marks of the
/// scripts whose words pass a line's box, as it's the field's last part.
struct CheckedFieldLineView: View {
    let line: CheckedFieldLook.Line

    var body: some View {
        Label {
            line.words
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Icon(systemImage: line.symbol, coloring: .inherited)
        }
        .labelStyle(CaptionLabelStyle(tone: line.tone))
        .frame(maxWidth: .infinity, alignment: .leading)
        .textMarkRoom(.vertical)
        .viewAccessibility(line.accessibility)
    }
}

#Preview("Checked field") {
    @Previewable @State var id = "asha@bank"
    ThemesPreview {
        VStack(alignment: .leading, spacing: 16) {
            CheckedField(Text(verbatim: "Payment ID"), text: $id, actionTitle: Text(verbatim: "Verify")) { _ in
                .accepted(Text(verbatim: "Asha Kumar"))
            }
            CheckedField(
                Text(verbatim: "Referral code"),
                text: .constant("OLD50"),
                actionTitle: Text(verbatim: "Apply")
            ) { _ in
                .rejected(ValidationMessage("This code has expired", reason: .unavailable))
            }
        }
        .frame(width: 320)
    }
}
