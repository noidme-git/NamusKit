import Foundation
import NamusKitContacts

/// Someone else's invite that the person opened, checked, and not yet acted on: who it's from, and how it came.
///
/// An ``InviteModel`` makes one when the person opens a link or scans a code; its ``InviteModel/sendRequest()`` asks
/// the invite's maker to become a contact.
public struct OpenedInvite: Sendable, Hashable, Identifiable {
    /// The invite, its signature and expiration date checked when it was opened.
    public let invite: Invite
    /// Who it's from, as the screen shows them: a contact already, a request either way, or a stranger, with a
    /// warning when their name is like a contact's.
    public var person: PersonSummary
    /// Whether the person scanned it from its maker's own screen, in person, which shows the keys are theirs: the
    /// contact the request makes is verified.
    public let isInPerson: Bool

    /// The invite's identifier.
    public var id: UUID {
        invite.id
    }

    /// Creates an opened invite, for example for a preview.
    ///
    /// - Parameters:
    ///   - invite: The invite.
    ///   - person: Who it's from, as the screen shows them.
    ///   - isInPerson: Whether it was scanned from its maker's own screen, in person.
    public init(invite: Invite, person: PersonSummary, isInPerson: Bool) {
        self.invite = invite
        self.person = person
        self.isInPerson = isInPerson
    }
}
