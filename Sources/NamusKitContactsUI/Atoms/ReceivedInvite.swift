import NamusKitContacts
import NamusKitIdentity

/// Someone the person was invited to ask, not yet asked: from their own invite, received as a link or a scanned
/// code, or from a contact card someone passed on. It says who they are, and how they came.
///
/// An ``InviteModel`` makes one when the person receives a link, a code or a card; its ``InviteModel/sendRequest()``
/// asks them to become a contact.
public struct ReceivedInvite: Sendable, Hashable, Identifiable {
    /// Who they are, and what they share about themselves: their own word in an invite, the word of whoever passed it
    /// on in a card.
    public let card: ContactCard
    /// Their signed invite, its signature and expiration date checked when it was received; nil for a card someone
    /// passed on.
    public let invite: Invite?
    /// Who it's from, as the screen shows them: a contact already, a request either way, or a stranger, with a
    /// warning when their name is like a contact's.
    public var person: PersonSummary
    /// Whether the person scanned their invite from its maker's own screen, in person, which shows the keys are
    /// theirs: the contact the request makes is verified. Never for a card.
    public let isInPerson: Bool

    /// The fingerprint of their public identity.
    public var id: Fingerprint {
        card.id
    }

    /// Creates a received invite from someone's own invite, for example for a preview.
    ///
    /// - Parameters:
    ///   - invite: Their invite.
    ///   - person: Who it's from, as the screen shows them.
    ///   - isInPerson: Whether it was scanned from its maker's own screen, in person.
    public init(invite: Invite, person: PersonSummary, isInPerson: Bool) {
        card = ContactCard(publicIdentity: invite.publicIdentity, profile: invite.profile)
        self.invite = invite
        self.person = person
        self.isInPerson = isInPerson
    }

    /// Creates a received invite from a contact card someone passed on, for example for a preview.
    ///
    /// - Parameters:
    ///   - card: The card.
    ///   - person: Who it's about, as the screen shows them.
    public init(card: ContactCard, person: PersonSummary) {
        self.card = card
        invite = nil
        self.person = person
        isInPerson = false
    }
}
