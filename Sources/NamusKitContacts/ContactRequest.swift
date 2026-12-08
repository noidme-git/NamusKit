import Foundation
import NamusKitIdentity

/// A request to become contacts that's waiting for an answer: one someone sent you, or one you sent.
///
/// A ``ContactStore`` keeps at most one pending request with each person, whichever way it went, so a request's ``id``
/// is the other person's: the ID the contact will have once it's accepted.
///
/// Each request ends once. You accept, decline or block one you received; you cancel or block one you sent, and it's
/// accepted when the other person's acceptance arrives, or when they ask you too. A newer request from the same person
/// replaces the one they sent before; a request expires once it has waited for the store's request lifetime; and when
/// more requests wait than the store keeps, the oldest from others go. Declining is silent: the sender isn't told.
public struct ContactRequest: Identifiable, Sendable, Hashable {
    /// Which way a request went.
    public enum Direction: Sendable, Hashable {
        /// Someone asked you.
        case incoming
        /// You asked someone.
        case outgoing
    }

    /// The other person's ID: the fingerprint of their public identity.
    public let id: Fingerprint

    /// Which way the request went.
    public let direction: Direction

    /// The other person's public identity: who sent it, or who you sent it to.
    public let publicIdentity: PublicIdentity

    /// What the other person shares about themselves: from their request, or for one you sent, from their invite or
    /// what you knew of them when you asked.
    public let profile: Profile

    /// When the request was made, by this device's clock: when it arrived, or when you sent it.
    public let date: Date

    /// The invite the request was made with: one of yours for a request you received, kept only if it was yours and
    /// unexpired when the request arrived; theirs for a request you sent.
    ///
    /// A request that came with one of your invites comes from someone who has the invite; an app may accept such
    /// requests without asking.
    public let invite: Invite?

    /// The identifier of the request message, which an acceptance names.
    let messageID: UUID

    /// The date in the request message, by its sender's clock, in whole seconds.
    let sentDate: Date

    /// Whether the contact this request makes is verified: true for a request you sent with an invite you scanned in
    /// person.
    let verifiesContact: Bool

    /// Creates a request; the store makes them.
    init(
        direction: Direction,
        publicIdentity: PublicIdentity,
        profile: Profile,
        date: Date,
        invite: Invite?,
        messageID: UUID,
        sentDate: Date,
        verifiesContact: Bool
    ) {
        id = publicIdentity.fingerprint
        self.direction = direction
        self.publicIdentity = publicIdentity
        self.profile = profile
        self.date = date
        self.invite = invite
        self.messageID = messageID
        self.sentDate = sentDate
        self.verifiesContact = verifiesContact
    }
}

extension ContactRequest {
    /// How a pending request ends. Every request starts pending and ends exactly once, in one of these.
    enum Resolution: Sendable, Hashable, CaseIterable {
        /// The person asked said yes: you, to a request you received; they, to one you sent. Two people who each ask
        /// the other accept each other.
        case accepted
        /// You said no to a request you received. The sender isn't told.
        case declined
        /// You blocked the other person.
        case blocked
        /// You took back a request you sent.
        case cancelled
        /// It waited longer than the request lifetime.
        case expired
        /// The person asking asked again with something new, and the newer request took the place of this one: they
        /// sent a newer request, or you asked again with an invite this one didn't carry.
        case replaced
        /// Newer requests from others pushed it out: the store keeps only so many waiting.
        case dropped
    }

    /// Whether a pending request going this way can end as `resolution`.
    ///
    /// Only the person asked can decline, so only a request you received can be declined; only the person asking can
    /// take a request back, so only one you sent can be cancelled. Only requests you received are dropped for room, as
    /// the ones you send are yours to cancel.
    func canEnd(as resolution: Resolution) -> Bool {
        switch (direction, resolution) {
        case (_, .accepted), (_, .blocked), (_, .expired), (_, .replaced):
            true
        case (.incoming, .declined), (.incoming, .dropped), (.outgoing, .cancelled):
            true
        case (.incoming, .cancelled), (.outgoing, .declined), (.outgoing, .dropped):
            false
        }
    }
}
