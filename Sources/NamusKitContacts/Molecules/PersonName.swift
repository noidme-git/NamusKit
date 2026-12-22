import NamusKitIdentity

/// What to call a person on screen, by one rule for every kit: a contact by their contact's name, and anyone else by
/// the start of their fingerprint, with the name they gave themselves kept apart.
///
/// Only a contact's name is one the person chose or accepted. A name someone who isn't a contact gave themselves, in an
/// invite, a request or a call, is their claim: shown as their name, a stranger could pass for a contact by calling
/// themselves "Mum". So it's their ``claimedName``, for a screen to show apart from ``name``, marked as theirs.
///
/// ```swift
/// let person = contact.map(PersonName.init) ?? PersonName(stranger: request.id, claimedName: request.profile.name)
/// Text(person.name)
/// if let claimed = person.claimedName {
///     Text(claimed)   // apart from the name, marked as theirs
/// }
/// ```
///
/// Pure value code: it doesn't log.
public struct PersonName: Sendable, Hashable {
    /// The name to show: a contact's ``Contact/displayName``, else the first sixteen digits of the person's
    /// fingerprint, in groups of four.
    public let name: String

    /// The name someone who isn't a contact gave themselves, cleaned as every name is, to show apart from ``name``;
    /// nil for a contact, and for someone who gave none.
    public let claimedName: String?

    /// What to call a contact: your nickname for them, else the name they gave, else the start of their fingerprint.
    public init(_ contact: Contact) {
        name = contact.displayName
        claimedName = nil
    }

    /// What to call someone who isn't a contact: the start of their fingerprint, with the name they gave themselves,
    /// if any, kept apart.
    ///
    /// - Parameters:
    ///   - fingerprint: The fingerprint of their public identity.
    ///   - claimedName: The name they gave themselves, such as their invite's or their request's; none by default.
    public init(stranger fingerprint: Fingerprint, claimedName: String? = nil) {
        name = fingerprint.formatted(.short)
        self.claimedName = NameCleaning.clean(claimedName)
    }
}
