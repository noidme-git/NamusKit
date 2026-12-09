import NamusKitContacts
import NamusKitIdentity

/// What sharing a contact passes on: their public identity and what they share about themselves, and nothing the
/// person sharing knows of them alone.
///
/// A nickname and whether the person checked their keys stay on the device. Whoever receives a card can ask the
/// contact to become theirs with NamusKitContacts:
///
/// ```swift
/// let request = try await contacts.makeRequest(to: card.publicIdentity, knownProfile: card.profile)
/// ```
///
/// A card is the word of whoever passes it on, so the receiving app shows the person as a stranger until they
/// answer. ``ContactProfileModel/share()`` makes one.
public struct ContactCard: Sendable, Hashable, Identifiable {
    /// The contact's public identity.
    public let publicIdentity: PublicIdentity
    /// What the contact shares about themselves, as their latest invite, request or acceptance said: their own name
    /// and app data.
    public let profile: Profile

    /// The fingerprint of the contact's public identity.
    public var id: Fingerprint {
        publicIdentity.fingerprint
    }

    /// Creates a card, such as one an app decoded from a message.
    ///
    /// - Parameters:
    ///   - publicIdentity: The contact's public identity.
    ///   - profile: What they share about themselves.
    public init(publicIdentity: PublicIdentity, profile: Profile) {
        self.publicIdentity = publicIdentity
        self.profile = profile
    }

    /// The card of `contact`: their public identity and their own profile, without the nickname or the verification.
    init(_ contact: Contact) {
        self.init(publicIdentity: contact.publicIdentity, profile: contact.profile)
    }
}
