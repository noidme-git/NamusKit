import NamusKitContacts
import NamusKitIdentity

/// What sharing a contact passes on: their public identity and what they share about themselves, and nothing the
/// person sharing knows of them alone.
///
/// A nickname and whether the person checked their keys stay on the device. The app sends a card's
/// ``rawRepresentation`` however it likes, and whoever receives it reads it back with ``init(rawRepresentation:)`` and
/// hands it to their ``InviteModel``, which shows who it's from, warns when their name is like a contact's, and asks
/// them:
///
/// ```swift
/// try await invites.receive(ContactCard(rawRepresentation: data))
/// try await invites.sendRequest()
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

    /// Creates a card.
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
