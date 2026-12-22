import NamusKitContacts
import NamusKitIdentity
import NamusKitUI

// Adapters from NamusKitContacts' and NamusKitIdentity's people to the summary every people screen shows. Each names
// the person by NamusKitContacts' PersonName, the one rule for every screen kit.

extension PersonSummary {
    /// How to show a contact: by their ``NamusKitContacts/Contact/displayName``, with the name they gave themselves
    /// beside a nickname, and verified when their keys were checked.
    ///
    /// - Parameters:
    ///   - contact: The contact.
    ///   - isBlocked: Whether the person viewing blocked them; false by default.
    ///   - image: Their picture; none by default.
    ///   - presence: Whether they're around; nothing by default.
    ///   - notice: A warning to show with them, such as that their keys changed; none by default.
    public init(
        _ contact: Contact,
        isBlocked: Bool = false,
        image: ImageReference? = nil,
        presence: Presence = .hidden,
        notice: SafetyNotice? = nil
    ) {
        let profileName = contact.profile.name
        self.init(
            id: contact.id,
            name: PersonName(contact).name,
            profileName: contact.nickname != nil && profileName != contact.nickname ? profileName : nil,
            relationship: .contact,
            isBlocked: isBlocked,
            image: image,
            verifications: contact.isVerified ? [.safetyNumber] : [],
            presence: presence,
            notice: notice
        )
    }

    /// How to show the other person in a request to become contacts: by the first sixteen digits of their
    /// fingerprint, with the name they gave, their own claim, apart. Never verified: they aren't a contact yet.
    ///
    /// - Parameters:
    ///   - request: The request, received or sent.
    ///   - isBlocked: Whether the person viewing blocked them; false by default.
    ///   - image: Their picture; none by default.
    ///   - presence: Whether they're around; nothing by default.
    ///   - notice: A warning to show with them, such as a name like a contact's; none by default.
    public init(
        _ request: ContactRequest,
        isBlocked: Bool = false,
        image: ImageReference? = nil,
        presence: Presence = .hidden,
        notice: SafetyNotice? = nil
    ) {
        self.init(
            request.publicIdentity,
            profile: request.profile,
            relationship: request.direction == .incoming ? .requestReceived : .requestSent,
            isBlocked: isBlocked,
            image: image,
            presence: presence,
            notice: notice
        )
    }

    /// How to show someone known by their public identity and what they share about themselves, such as whoever
    /// made an invite: by the first sixteen digits of their fingerprint, with the name they gave, their own claim,
    /// apart.
    ///
    /// - Parameters:
    ///   - publicIdentity: Their public identity.
    ///   - profile: What they share about themselves; nothing by default.
    ///   - relationship: How the person viewing knows them; a stranger by default.
    ///   - isBlocked: Whether the person viewing blocked them; false by default.
    ///   - image: Their picture; none by default.
    ///   - presence: Whether they're around; nothing by default.
    ///   - notice: A warning to show with them, such as a name like a contact's; none by default.
    public init(
        _ publicIdentity: PublicIdentity,
        profile: Profile = Profile(),
        relationship: Relationship = .stranger,
        isBlocked: Bool = false,
        image: ImageReference? = nil,
        presence: Presence = .hidden,
        notice: SafetyNotice? = nil
    ) {
        let id = publicIdentity.fingerprint
        let person = PersonName(stranger: id, claimedName: profile.name)
        self.init(
            id: id,
            name: person.name,
            claimedName: person.claimedName,
            relationship: relationship,
            isBlocked: isBlocked,
            image: image,
            presence: presence,
            notice: notice
        )
    }

    /// How to show someone known by their ID alone, such as a blocked stranger: by the first sixteen digits of
    /// their fingerprint.
    init(stranger id: Fingerprint, isBlocked: Bool, image: ImageReference?, presence: Presence) {
        self.init(
            id: id,
            name: PersonName(stranger: id).name,
            relationship: .stranger,
            isBlocked: isBlocked,
            image: image,
            presence: presence
        )
    }
}
