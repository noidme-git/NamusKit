/// What went wrong when a source was asked what it knows of people.
///
/// An app's own sources throw it, and so do the kit's adapters: a log writes only its case.
public enum TrustError: Error, Sendable, Hashable {
    /// The source can't answer now, such as with no network, or before the person allows access to their contacts.
    case unavailable
    /// The source's backend refused to answer, such as for a sign-in it doesn't accept.
    case refused
}
