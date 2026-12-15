/// Why a sign-in step was refused: what the app's submit throws, so a ``SignInTemplate`` writes the reason and hands it
/// to the app's fields, which say it in the app's words.
///
/// ```swift
/// SignInTemplate(step: $step) { signIn in
///     PhoneField(code: callingCode, number: $number, isValid: signIn.rejection != .invalidIdentifier) { pickCode() }
/// } code: { signIn in
///     CodeField(code: $code, isInvalid: signIn.rejection == .wrongCode)
/// } submit: { step in
///     try await auth.submit(step) // throws SignInRejection.wrongCode for a wrong code
/// }
/// ```
///
/// Any other error the submit throws is a failure, such as no connection: the template writes it as one, and the proxy
/// says the step failed.
public enum SignInRejection: Error, Sendable, Hashable, CaseIterable {
    /// People hadn't agreed to what the sign-in asks them to: the template refuses this itself, before the app's
    /// submit runs.
    case consentMissing
    /// The identifier isn't one the app can sign in with, such as a number that isn't a phone number.
    case invalidIdentifier
    /// The code isn't the one the app sent.
    case wrongCode
    /// The code was right but is too old: people ask for a new one.
    case expiredCode
    /// People tried too many times, and must wait before trying again.
    case tooManyAttempts
    /// Another reason the app gives, which the kit has no case for.
    case other
}
