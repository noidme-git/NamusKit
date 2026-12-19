import SwiftUI

/// The states the sign-in is shown in: the number to fill in; a number the sample refuses; the code step, with a new
/// code a wait away; a wrong code; and the code step once a new code may be sent.
enum SignInState: PageState {
    case phone
    case invalidNumber
    case code
    case wrongCode
    case resendReady

    static let gallery = SignInState.phone
}

/// A sign-in as the page keeps it: the step, the number and code typed, the consent, when a new code may be sent, why
/// the sample last refused a step, and whether the person is in. Its `submit` stands for the app's server.
struct SignInDraft: Equatable {
    /// How long after a code is sent another may be asked for.
    static let resendWait: TimeInterval = 30
    /// The code the sample's server sends.
    static let sentCode = "246810"

    /// The step the person is on: moving to another takes the last refusal away.
    var step: SignInStep {
        didSet {
            if step != oldValue {
                refusal = nil
            }
        }
    }

    /// The calling code chosen.
    var callingCode = SampleCallingCodes.all[0]
    /// The number typed, without its calling code.
    var number = ""
    /// The code typed.
    var code = ""
    /// Whether the person agreed to the terms: off until they tick it.
    var agrees = false
    /// When another code may be asked for.
    private(set) var resendAvailableAt: Date
    /// Why the sample refused the step's last submit; nil once the step changes or is submitted again.
    private(set) var refusal: SignInRejection?
    /// Whether the code was accepted.
    private(set) var isSignedIn = false

    /// The sign-in in `state`, its waits measured from `now`.
    init(_ state: SignInState, now: Date) {
        step = .identifier
        resendAvailableAt = now
        switch state {
        case .phone:
            break
        case .invalidNumber:
            number = "98765"
            agrees = true
            refusal = .invalidIdentifier
        case .code, .wrongCode, .resendReady:
            step = .code
            number = "9000000100"
            agrees = true
            if state == .code {
                resendAvailableAt = now.addingTimeInterval(Self.resendWait)
            } else if state == .wrongCode {
                code = "135791"
                refusal = .wrongCode
                resendAvailableAt = now.addingTimeInterval(Self.resendWait / 2)
            }
        }
    }

    /// Whether the number is a mobile number for the calling code: its count of digits, and nothing else.
    var isNumberValid: Bool {
        number.count == SampleCallingCodes.numberLength(of: callingCode)
            && number.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The number with its calling code, as the code step says where the code went.
    var fullNumber: String {
        "\(SampleCallingCodes.title(of: callingCode)) \(number)"
    }

    /// Checks `step` as the sample's server does at `now`: a number the code takes sends a code, with a wait before
    /// another; the code sent signs the person in. Throws why it refuses either, which it keeps as the refusal.
    mutating func submit(_ step: SignInStep, at now: Date) throws {
        refusal = nil
        switch step {
        case .identifier:
            guard isNumberValid else { throw refuse(.invalidIdentifier) }
            code = ""
            resendAvailableAt = now.addingTimeInterval(Self.resendWait)
        case .code:
            guard code == Self.sentCode else { throw refuse(.wrongCode) }
            isSignedIn = true
        }
    }

    /// Sends a new code at `now`: clears the code typed and the refusal, and starts the wait again.
    mutating func resend(at now: Date) {
        code = ""
        refusal = nil
        resendAvailableAt = now.addingTimeInterval(Self.resendWait)
    }

    /// Keeps `reason` as the refusal, and gives it back to throw.
    private mutating func refuse(_ reason: SignInRejection) -> SignInRejection {
        refusal = reason
        return reason
    }
}

/// Signing in with a mobile number: the number, its calling code chosen from a dialog, and the terms agreed to; then
/// the code texted to it, with a new code a short wait away and a way back to change the number. Once the code is
/// accepted, the first run takes its place.
///
/// It fills the sign-in template with a ``PhoneField`` and a ``CodeField``, each with the sample's refusal said in the
/// danger role under it; a ``CooldownButton`` that sends a new code once the wait is over; the consent checkbox, which
/// starts off; a ``Footnote`` on what the number is for; and an ``ActionBar`` that waits while a step is checked.
/// Apple's own sign-in buttons would go in the template's alternatives; the sample has none to show.
struct SignInPage: View {
    @State private var draft: SignInDraft
    @State private var isChoosingCode = false
    @Environment(\.resolvedTheme) private var theme

    /// The sign-in in `state`, its waits measured from `now`. The state sets the page up once, as it opens; the shell
    /// draws a state it switches to afresh, with `.id(state)`.
    init(state: SignInState, now: Date = .now) {
        _draft = State(initialValue: SignInDraft(state, now: now))
    }

    var body: some View {
        if draft.isSignedIn {
            OnboardingPage(state: .welcome)
        } else {
            signIn
        }
    }

    private var signIn: some View {
        SignInTemplate(step: $draft.step, consent: $draft.agrees) { _ in
            VStack(alignment: .leading, spacing: theme.spacing.small) {
                PhoneField(
                    code: draft.callingCode,
                    number: $draft.number,
                    isValid: draft.refusal != .invalidIdentifier
                ) {
                    isChoosingCode = true
                }
                if draft.refusal == .invalidIdentifier {
                    let digits = SampleCallingCodes.numberLength(of: draft.callingCode)
                    Text(verbatim: "Enter a \(digits)-digit mobile number.")
                        .textRole(.danger)
                }
            }
        } code: { signIn in
            VStack(alignment: .leading, spacing: theme.spacing.medium) {
                CodeField(
                    code: $draft.code,
                    length: SignInDraft.sentCode.count,
                    isInvalid: draft.refusal == .wrongCode,
                    label: Text(verbatim: "Code")
                )
                if draft.refusal == .wrongCode {
                    Text(verbatim: "That code isn't right. Check the message, or send a new one.")
                        .textRole(.danger)
                }
                CooldownButton(String("Send a New Code"), availableAt: draft.resendAvailableAt) {
                    draft.resend(at: .now)
                }
                Button(String("Change Number")) {
                    signIn.back()
                }
                .buttonStyle(TextButtonStyle())
            }
        } brand: {
            SignInHeading(step: draft.step, number: draft.fullNumber)
        } consentLabel: {
            Text(verbatim: "I agree to the Terms of Service and the Privacy Policy")
        } footnote: {
            Footnote(String("Your number is only used to sign you in. Messaging rates may apply."))
        } bar: { signIn in
            ActionBar(
                isLoading: signIn.isSubmitting,
                primary: BarAction(String(signIn.step == .identifier ? "Next" : "Verify")) {
                    signIn.submit()
                }
            )
        } submit: { step in
            try draft.submit(step, at: .now)
        }
        .sampleCallingCodeDialog(isPresented: $isChoosingCode, selection: $draft.callingCode)
    }
}

/// What the sign-in asks for on each step, over its field: a heading, and a line under it.
private struct SignInHeading: View {
    let step: SignInStep
    /// The number with its calling code, which the code step says the code went to.
    let number: String

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.small) {
            IconTile(Icon(systemImage: step == .identifier ? "iphone" : "message.fill"), fill: .accent)
            Text(verbatim: step == .identifier ? "Enter your mobile number" : "Enter the code")
                .textRole(.title)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            Text(verbatim: step == .identifier
                ? "We'll text you a code to check it's you."
                : "We texted a \(SignInDraft.sentCode.count)-digit code to \(number).")
                .textRole(.secondary)
        }
        .multilineTextAlignment(.center)
    }
}

#Preview("Sign in") {
    PagePreview(.signIn) { (state: SignInState) in
        SignInPage(state: state)
    }
}
