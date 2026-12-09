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
    /// A request that came with one of your invites comes from someone who has the invite. But an invite works for
    /// anyone who holds it, as often as they like, until it expires: a link that's forwarded or posted works for
    /// strangers too. So accept such a request without asking only if your app still honours that invite, by its
    /// ``Invite/id``: one meant for a single use and not used yet, or one the person hasn't taken back.
    public let invite: Invite?

    /// The identifier of the request message, which an acceptance names.
    let messageID: UUID

    /// The date in the request message, by its sender's clock, in whole seconds: when the request was made.
    let messageDate: Date

    /// When the copy of the request that arrived was sent, by its sender's clock, in whole seconds; for a request you
    /// sent, when it was made.
    let sendDate: Date

    /// Whether the contact this request makes is verified: true for a request you sent with an invite you scanned in
    /// person.
    let verifiesContact: Bool

    /// Creates a request to show, for example in a preview or an app's tests. A store makes the requests it keeps.
    ///
    /// - Parameters:
    ///   - direction: Which way the request went.
    ///   - publicIdentity: The other person's public identity.
    ///   - profile: What the other person shares about themselves.
    ///   - date: When the request arrived, or when you sent it.
    ///   - invite: The invite the request was made with, if any.
    public init(
        direction: Direction,
        publicIdentity: PublicIdentity,
        profile: Profile = Profile(),
        date: Date,
        invite: Invite? = nil
    ) {
        let messageDate = RecordValue.truncated(date)
        self.init(
            direction: direction,
            publicIdentity: publicIdentity,
            profile: profile,
            date: date,
            invite: invite,
            messageID: UUID(),
            messageDate: messageDate,
            sendDate: messageDate,
            verifiesContact: false
        )
    }

    /// Creates a request with everything a store keeps about it.
    init(
        direction: Direction,
        publicIdentity: PublicIdentity,
        profile: Profile,
        date: Date,
        invite: Invite?,
        messageID: UUID,
        messageDate: Date,
        sendDate: Date,
        verifiesContact: Bool
    ) {
        id = publicIdentity.fingerprint
        self.direction = direction
        self.publicIdentity = publicIdentity
        self.profile = profile
        self.date = date
        self.invite = invite
        self.messageID = messageID
        self.messageDate = messageDate
        self.sendDate = sendDate
        self.verifiesContact = verifiesContact
    }

    /// The same request, its contact verified once made.
    func makingVerifiedContact() -> ContactRequest {
        ContactRequest(
            direction: direction,
            publicIdentity: publicIdentity,
            profile: profile,
            date: date,
            invite: invite,
            messageID: messageID,
            messageDate: messageDate,
            sendDate: sendDate,
            verifiesContact: true
        )
    }
}
