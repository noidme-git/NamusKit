/// The one status a name shows from where a person stands with the person using the app: that they're one of the
/// app's operators, or that their account is new.
///
/// It's what `TrustAssessment.highlight` says, and NamusKitUI's `Highlight` shows it, in the app's own words, symbol
/// and tone for each, so the kit adds no words. An operator's status helps people tell the service's own support
/// from a stranger who poses as it, and a new account's, someone who just joined.
///
/// Pure value code: it doesn't log.
public enum TrustHighlight: Sendable, Hashable, CaseIterable {
    /// One of the app's operators, by one of the operators' own keys: someone who runs the service, such as its
    /// support.
    case official
    /// An account no source has seen, or first seen only recently, of someone other than the person using the app or
    /// an operator.
    case newAccount
}
