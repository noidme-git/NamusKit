/// The choices an app makes about a person's profile: whether it passes on contacts whose keys the person hasn't
/// checked.
///
/// ```swift
/// let profile = ContactProfileModel(
///     id: contact.id,
///     ownIdentity: identity.publicIdentity,
///     contacts: store,
///     blocks: blocks,
///     delivery: outbox,
///     policy: ContactProfilePolicy(sharesUnverifiedContacts: true)
/// )
/// ```
public struct ContactProfilePolicy: Sendable, Hashable {
    /// Whether ``ContactProfileModel/share()`` passes on contacts whose keys the person hasn't checked; false by
    /// default, so a card passed on can be trusted as far as the person's own check goes.
    public var sharesUnverifiedContacts: Bool

    /// Creates a policy.
    ///
    /// - Parameter sharesUnverifiedContacts: Whether sharing passes on contacts whose keys the person hasn't checked;
    ///   false by default.
    public init(sharesUnverifiedContacts: Bool = false) {
        self.sharesUnverifiedContacts = sharesUnverifiedContacts
    }
}
