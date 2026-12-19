/// Where a sign-in is: asking who people are, or for the code the app sent them.
///
/// The app keeps it, and a ``SignInTemplate`` moves it on to ``code`` once the app accepts the identifier, and back
/// with its Back button. The app may move it too, such as back to ``identifier`` after a code expired.
public enum SignInStep: Sendable, Hashable, CaseIterable {
    /// People give who they are: a phone number, an email address or a user name.
    case identifier
    /// People give the code the app sent to that identifier.
    case code
}
