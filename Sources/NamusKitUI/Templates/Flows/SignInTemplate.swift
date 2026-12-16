import NamusKitCore
import SwiftUI

/// A sign-in in two steps, in the middle of the screen: who people are, then the code the app sent them, with the
/// app's brand above and other ways to sign in below.
///
/// The app keeps the ``SignInStep`` and passes each step's field, which gets a ``SignInProxy``; the template draws the
/// step's field, moves the keyboard's focus to it as the step changes, and runs the app's `submit` when people press
/// Return or the app's bar submits. Once the app accepts the identifier the template moves on to the code; once it
/// accepts the code, the next move is the app's. On the code step, Back takes people to the identifier again, in place
/// of the navigation's own back button. Each other part is a slot the app gives or leaves out:
///
/// - `identifier` and `code`: the steps' fields, such as a ``PhoneField`` or an email field, then a ``CodeField``,
///   which sets its own keyboard and lets the keyboard fill in a code that came by message.
/// - `brand`: the app's art or name, above the step.
/// - `alternatives`: Apple's own Sign in with Apple and passkey buttons, drawn as the app gives them, never restyled,
///   under the field, so people see them without scrolling.
/// - `consentLabel`: given a `consent` binding, the label of a checkbox people tick before they sign in, such as
///   agreeing to the terms. Start it off.
/// - `footnote`: a note under it, such as a link to the terms or the cost of a message.
/// - `bar`: what people press to go on, pinned at the bottom: usually an ``ActionBar`` whose action calls the proxy's
///   `submit()` and which waits while it's `isSubmitting`.
///
/// ```swift
/// SignInTemplate(step: $step, consent: $agreesToTerms) { signIn in
///     PhoneField(code: callingCode, number: $number, isValid: signIn.rejection != .invalidIdentifier) { pickCode() }
/// } code: { signIn in
///     CodeField(code: $code, isInvalid: signIn.rejection == .wrongCode)
/// } brand: {
///     Image("Logo")
/// } alternatives: {
///     SignInWithAppleButton(.signIn) { configure($0) } onCompletion: { finish($0) }
/// } consentLabel: {
///     Text("I agree to the Terms of Service")
/// } bar: { signIn in
///     ActionBar(isLoading: signIn.isSubmitting, primary: BarAction("Continue") { signIn.submit() })
/// } submit: { step in
///     try await auth.submit(step, number: number, code: code)
/// }
/// ```
///
/// A submit the app refuses throws a ``SignInRejection``, which the template writes and hands to the fields through
/// the proxy, so the app says why in its words; any other error is a failure, which the proxy says too. Either moves
/// VoiceOver to the step's field, but for a refused code, whose ``CodeField`` says so itself. A refusal or a failure
/// counts only on the step it was submitted from: where people went back while the app checked their code, it's
/// written, and the identifier step shows nothing of it. Without the consent the app asks for, a submit is refused
/// before the app's submit runs: the template says "Agree to continue." under the checkbox, VoiceOver moves there,
/// and people feel the theme's warning haptic, as they do for each refusal. The alternatives take no taps until people
/// agree, and VoiceOver says why after each: "Agree to continue."
///
/// VoiceOver reads the template as a container: the brand, the step's field, the checkbox, its note and the
/// alternatives, then the bar. The template writes to the log under "ui.sign-in-template": at notice when it appears
/// and goes, and each step as it's first shown and changes; at info each submit; at warning each refusal, with its
/// reason; and at error each failure, with the error's type and case. Never the identifier, the code or the app's
/// words.
///
/// Don't use it to create an account with more than an identifier and a code: that's a ``FormTemplate``, or a
/// ``StepFlowTemplate`` for several steps.
///
/// - Made of: the template frame, a centred scroll view of the app's step faded in as the step changes, a toolbar back
///   button, a `Toggle` in the ``SelectionMarkToggleStyle``, a line in the theme's danger text role, and the theme's
///   warning haptic.
/// - Used by: an app's sign-in and sign-up screens.
public struct SignInTemplate<
    Identifier: View, Code: View, Brand: View, Alternatives: View, Consent: View, Note: View, Bar: View
>: View {
    private let step: Binding<SignInStep>
    private let consent: Binding<Bool>?
    private let identifier: (SignInProxy) -> Identifier
    private let code: (SignInProxy) -> Code
    private let brand: Brand
    private let alternatives: Alternatives
    private let consentLabel: Consent
    private let footnote: Note
    private let bar: (SignInProxy) -> Bar
    private let submit: @MainActor (SignInStep) async throws -> Void

    /// The step being submitted, while the app's submit runs.
    @State private var submitting: SignInStep?
    /// Why the step's last submit was refused.
    @State private var rejection: SignInRejection?
    /// Whether the step's last submit failed.
    @State private var hasFailed = false
    /// How many submits were refused or failed, each of which plays the warning haptic.
    @State private var refusals = 0
    @FocusState private var focus: SignInStep?
    /// The step's field, where VoiceOver moves once the app refuses the step or the submit fails.
    @AccessibilityFocusState private var fieldFocus: SignInStep?
    @AccessibilityFocusState private var isConsentNeededFocused: Bool

    /// Creates a sign-in.
    ///
    /// - Parameters:
    ///   - step: The step people are on: the template moves it on to the code once the app accepts the identifier,
    ///     and back with Back.
    ///   - consent: Whether people agreed to what the sign-in asks them to, which they must before they go on; nil
    ///     where the app asks nothing.
    ///   - identifier: The identifier step's field, given the proxy.
    ///   - code: The code step's field, given the proxy.
    ///   - brand: The app's art or name, above the step. None by default.
    ///   - alternatives: Apple's sign-in and passkey buttons, as the app makes them. None by default.
    ///   - consentLabel: The consent checkbox's label, shown where `consent` is given. None by default.
    ///   - footnote: A note under the checkbox, such as a link to the terms. None by default.
    ///   - bar: What people press to go on, given the proxy, pinned at the bottom, which draws its own surface, as an
    ///     ``ActionBar`` does. None by default.
    ///   - submit: Checks the step people submitted: returns once the app accepts it, throws a ``SignInRejection`` to
    ///     refuse it, or another error where it failed.
    public init(
        step: Binding<SignInStep>,
        consent: Binding<Bool>? = nil,
        @ViewBuilder identifier: @escaping (SignInProxy) -> Identifier,
        @ViewBuilder code: @escaping (SignInProxy) -> Code,
        @ViewBuilder brand: () -> Brand = { EmptyView() },
        @ViewBuilder alternatives: () -> Alternatives = { EmptyView() },
        @ViewBuilder consentLabel: () -> Consent = { EmptyView() },
        @ViewBuilder footnote: () -> Note = { EmptyView() },
        @ViewBuilder bar: @escaping (SignInProxy) -> Bar = { _ in EmptyView() },
        submit: @escaping @MainActor (SignInStep) async throws -> Void
    ) {
        self.step = step
        self.consent = consent
        self.identifier = identifier
        self.code = code
        self.brand = brand()
        self.alternatives = alternatives()
        self.consentLabel = consentLabel()
        self.footnote = footnote()
        self.bar = bar
        self.submit = submit
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The sign-in.
    public var body: some View {
        let current = step.wrappedValue
        let proxy = SignInProxy(
            step: current,
            isSubmitting: submitting != nil,
            rejection: rejection,
            hasFailed: hasFailed,
            submit: { startSubmitting() },
            back: { goBack() }
        )
        TemplateFrame(
            SignInTemplateEvents.self,
            phase: .loaded,
            refresh: nil
        ) { arrangement in
            TemplateCentredColumn(inset: arrangement.readableInset(in: arrangement.width)) {
                VStack(spacing: theme.spacing.xLarge) {
                    brand
                    TemplateStepContainer(step: current) {
                        stepField(current, proxy: proxy)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onSubmit {
                        proxy.submit()
                    }
                    if current == .identifier {
                        consentRow
                        alternatives
                            .disabled(!SignInTemplateLook.alternativesEnabled(hasConsent: consent?.wrappedValue))
                            .viewAccessibility(SignInTemplateLook.alternatives(hasConsent: consent?.wrappedValue))
                    }
                }
                .padding(.vertical, theme.spacing.xLarge)
            }
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { _ in
            EmptyView()
        } bottom: {
            bar(proxy)
                .disabled(proxy.isSubmitting)
        }
        .modifier(TemplateStepBack(isShown: SignInTemplateLook.showsBack(on: current)) { goBack() })
        .haptic(.warning, trigger: refusals)
        .onChange(of: current, initial: true) { previous, shown in
            SignInTemplateEvents(log: log).step(shown)
            guard shown != previous else { return }
            rejection = nil
            hasFailed = false
            focus = shown
        }
        .onChange(of: consent?.wrappedValue) { _, agrees in
            if agrees == true, rejection == .consentMissing {
                rejection = nil
            }
        }
        .task(id: submitting) {
            await finishSubmitting()
        }
    }

    /// The field of `step`, which takes the keyboard's focus as the step changes to it, and VoiceOver's once the app
    /// refuses the step or the submit fails.
    @ViewBuilder
    private func stepField(_ step: SignInStep, proxy: SignInProxy) -> some View {
        switch step {
        case .identifier:
            identifier(proxy)
                .focused($focus, equals: .identifier)
                .accessibilityFocused($fieldFocus, equals: .identifier)
        case .code:
            code(proxy)
                .focused($focus, equals: .code)
                .accessibilityFocused($fieldFocus, equals: .code)
        }
    }

    /// The consent checkbox where the app asks for consent, with "Agree to continue." under it once a submit was
    /// refused for it, then the footnote.
    @ViewBuilder
    private var consentRow: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            if let consent {
                Toggle(isOn: consent) {
                    consentLabel
                }
                .toggleStyle(.selectionMark)
                if rejection == .consentMissing {
                    Text(SignInTemplateLook.consentNeededWords)
                        .textRole(.danger)
                        .viewAccessibility(SignInTemplateLook.consentNeeded)
                        .accessibilityFocused($isConsentNeededFocused)
                }
            }
            footnote
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A submit, from Return or the app's bar: ignored while one runs; refused where people haven't agreed, which
    /// takes VoiceOver to why; otherwise starts the app's submit of the step.
    private func startSubmitting() {
        let current = step.wrappedValue
        let start = SignInTemplateLook.start(
            current,
            hasConsent: consent?.wrappedValue,
            isSubmitting: submitting != nil,
            events: SignInTemplateEvents(log: log)
        )
        switch start {
        case .ignored:
            break
        case .refused:
            rejection = .consentMissing
            hasFailed = false
            refusals += 1
            isConsentNeededFocused = true
        case .started:
            rejection = nil
            hasFailed = false
            submitting = current
        }
    }

    /// Runs the app's submit once a submit started it, and, when it returns, moves on or says why not, on the step it
    /// was submitted from.
    private func finishSubmitting() async {
        guard let submitted = submitting else { return }
        let ending = await SignInTemplateLook.run(submitted, events: SignInTemplateEvents(log: log), submit: submit)
        switch SignInTemplateLook.settle(ending, of: submitted, on: step.wrappedValue) {
        case .nothing:
            break
        case .moveOn(let next):
            step.wrappedValue = next
        case .refuse(let reason, let focusesField):
            rejection = reason
            refusals += 1
            if focusesField {
                fieldFocus = submitted
            }
        case .fail:
            hasFailed = true
            refusals += 1
            fieldFocus = submitted
        }
        submitting = nil
    }

    /// Back, from the toolbar or the proxy: from the code to the identifier.
    private func goBack() {
        guard SignInTemplateLook.showsBack(on: step.wrappedValue) else { return }
        step.wrappedValue = .identifier
    }
}

/// What a sign-in's fields and bar act with: the step, whether the app's submit is running, why the last submit was
/// refused or whether it failed, and submitting and going back.
///
/// The template gives one to each step's field and to the bar as it draws them, so a field shows the app's words for
/// a refusal and the bar waits while a submit runs.
@MainActor
public struct SignInProxy {
    private let start: @MainActor () -> Void
    private let goBack: @MainActor () -> Void

    /// The step people are on.
    public let step: SignInStep

    /// Whether the app's submit is running: the bar is disabled until it ends.
    public let isSubmitting: Bool

    /// Why the step's last submit was refused: the reason the app's submit threw, or ``SignInRejection/consentMissing``
    /// where people hadn't agreed; nil once people submit again or the step changes.
    public let rejection: SignInRejection?

    /// Whether the step's last submit failed, such as for want of a connection; false once people submit again or the
    /// step changes.
    public let hasFailed: Bool

    /// A proxy on `step`, submitting through `submit` and going back through `back`.
    init(
        step: SignInStep,
        isSubmitting: Bool,
        rejection: SignInRejection?,
        hasFailed: Bool,
        submit: @escaping @MainActor () -> Void,
        back: @escaping @MainActor () -> Void
    ) {
        self.step = step
        self.isSubmitting = isSubmitting
        self.rejection = rejection
        self.hasFailed = hasFailed
        start = submit
        goBack = back
    }

    /// Submits the step: runs the app's submit where people agreed to what the app asks; while a submit runs, does
    /// nothing.
    public func submit() {
        start()
    }

    /// Goes back from the code to the identifier, as Back does, such as for a "Change number" link.
    public func back() {
        goBack()
    }
}
