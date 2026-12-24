import NamusKitUI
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
    var callingCode = SamplePhoneNumber.callingCode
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
            number = String(SamplePhoneNumber.digits.prefix(5))
            agrees = true
            refusal = .invalidIdentifier
        case .code, .wrongCode, .resendReady:
            step = .code
            number = SamplePhoneNumber.digits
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

    /// Whether the number is a mobile number for the calling code: its digits, as many as the code's numbers take,
    /// starting with one they may.
    var isNumberValid: Bool {
        SampleCallingCodes.mobileNumber(after: callingCode).accepts(number)
    }

    /// The number with its calling code, in `locale`, as the code step says where the code went.
    func fullNumber(in locale: Locale) -> String {
        SampleCallingCodes.fullNumber(number, after: callingCode, in: locale)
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
/// It fills the sign-in template's steps, each under a heading of what it asks for, which changes with the step: a
/// ``PhoneField``, then a ``CodeField``, each with the sample's refusal said in the danger role under it, and a
/// ``CooldownButton`` that sends a new code once the wait is over. Under the number come the consent checkbox, which
/// agrees to the terms alone and starts off, and a ``Footnote`` that is the privacy notice: what the number is for,
/// with the full notice a tap away. An ``ActionBar`` waits while a step is checked. The template's brand is the app's
/// mark, which the sample leaves out, and Apple's own sign-in buttons would go in its alternatives; the sample has
/// none to show.
struct SignInPage: View {
    /// The privacy notice in full, behind the note's Learn more: what the number is for, how long it's kept, and what
    /// the person can do about it.
    private static let privacyNotice = """
        We use your mobile number only to sign you in: we text a code to it, and it tells us the account is yours. We \
        keep it while you have an account, and we never sell it or use it for ads. You can see or change it in \
        Settings, and deleting your account erases it. For a question or a complaint about your data, contact us; you \
        can also complain to your data protection authority.
        """

    @State private var draft: SignInDraft
    @State private var isChoosingCode = false
    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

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
            VStack(alignment: .leading, spacing: theme.spacing.xLarge) {
                SignInHeading(
                    systemImage: "iphone",
                    title: "Enter your mobile number",
                    detail: "We'll text you a code to check it's you."
                )
                VStack(alignment: .leading, spacing: theme.spacing.small) {
                    PhoneField(
                        code: draft.callingCode,
                        number: $draft.number,
                        isValid: draft.refusal != .invalidIdentifier
                    ) {
                        isChoosingCode = true
                    }
                    if draft.refusal == .invalidIdentifier {
                        Text(verbatim: SampleCallingCodes.mobileNumber(after: draft.callingCode).message)
                            .textRole(.danger)
                    }
                }
            }
        } code: { signIn in
            VStack(alignment: .leading, spacing: theme.spacing.xLarge) {
                SignInHeading(
                    systemImage: "message.fill",
                    title: "Enter the code",
                    detail: "We texted a \(SignInDraft.sentCode.count)-digit code to \(draft.fullNumber(in: locale))."
                )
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
            }
        } consentLabel: {
            Text(verbatim: "I agree to the Terms of Service")
        } footnote: {
            Footnote(
                String("Your number is only used to sign you in. Messaging rates may apply."),
                learnMore: Text(verbatim: Self.privacyNotice)
            )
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

/// What a step of the sign-in asks for, at the top of the step, so it changes with the step: a symbol, a heading and a
/// line under it, centred across the step.
private struct SignInHeading: View {
    let systemImage: String
    let title: String
    let detail: String

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.small) {
            IconTile(Icon(systemImage: systemImage), fill: .accent)
            Text(verbatim: title)
                .textRole(.title)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            Text(verbatim: detail)
                .textRole(.secondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}

#Preview("Sign in") {
    PagePreview(.signIn) { (state: SignInState) in
        SignInPage(state: state)
    }
}
