import NamusKitIdentity
import NamusKitUI

/// How a people screen shows one person: a row of a contact list, a request waiting for an answer, the top of a
/// profile, or whoever an invite or a card the person received is from.
///
/// Every part is ready for NamusKitUI's views: ``name`` and ``colorSeed`` for an `Avatar`, ``image`` for the app's
/// `ImageLoader`, ``verifications`` for `VerificationBadge`s, ``presence`` in the words every screen uses, and
/// ``notice`` for a `Banner` that warns about someone who may not be who they seem.
///
/// ```swift
/// ListRow(person.name) {
///     Avatar(person.name, colorSeed: person.colorSeed)
/// } trailing: {
///     ForEach(person.verifications) { verification in
///         VerificationBadge(verification)
///     }
/// }
/// ```
///
/// Only a contact's ``name`` is one the person viewing chose or accepted. Anyone else shows by the start of their
/// fingerprint, and the name they gave themselves is their claim, kept apart as ``claimedName``: show it marked as
/// theirs, never as their name, and show the ``notice`` when there is one. It's NamusKitContacts' `PersonName` rule,
/// the one every screen kit follows.
public struct PersonSummary: Sendable, Hashable, Identifiable {
    /// How the person viewing knows someone.
    public enum Relationship: Sendable, Hashable, CaseIterable {
        /// One of their contacts.
        case contact
        /// Someone who asked to become their contact, waiting for an answer.
        case requestReceived
        /// Someone they asked to become a contact, who hasn't answered yet.
        case requestSent
        /// Someone they know only by an invite, or a block: neither a contact nor a request.
        case stranger
    }

    /// The fingerprint of the person's public identity: the ID their contact has, or will have.
    public var id: Fingerprint
    /// The name to show: for a contact, a nickname the person viewing gave them, else the name they gave themselves;
    /// else the first sixteen digits of their fingerprint. A `String`, not a `Text`, since an `Avatar` makes initials
    /// from it.
    public var name: String
    /// A contact's name for themselves, when a nickname shows instead and the two differ; nil otherwise.
    public var profileName: String?
    /// The name someone who isn't a contact gave themselves, their own claim, to show apart from ``name`` and marked as
    /// theirs; nil for a contact, and for someone who gave none.
    public var claimedName: String?
    /// How the person viewing knows them.
    public var relationship: Relationship
    /// Whether the person viewing blocked them.
    public var isBlocked: Bool
    /// Their picture, for the app's `ImageLoader`; nil to show initials.
    public var image: ImageReference?
    /// What picks their avatar's colour: their fingerprint's hexadecimal digits, so the colour stays when a name
    /// changes. NamusKitUI's logs never write it.
    public var colorSeed: String
    /// What was checked about them, in the order the badges show, as NamusKitUI's `ProfileSummary` has it:
    /// ``NamusKitUI/VerificationKind/safetyNumber`` for a contact whose keys the person viewing checked; empty while
    /// nothing is.
    public var verifications: [VerificationKind]
    /// Whether they're around, as far as the app shows it; nothing by default.
    public var presence: Presence
    /// A warning to show with them, such as a name like one of the person's contacts' with other keys; nil for none.
    public var notice: SafetyNotice?

    /// Creates a summary from its parts, for example for a preview. The adapters in this kit make one from a
    /// contact, a request or a public identity.
    ///
    /// - Parameters:
    ///   - id: The fingerprint of the person's public identity.
    ///   - name: The name to show.
    ///   - profileName: A contact's name for themselves, when a nickname shows instead; none by default.
    ///   - claimedName: The name someone who isn't a contact gave themselves; none by default.
    ///   - relationship: How the person viewing knows them.
    ///   - isBlocked: Whether the person viewing blocked them; false by default.
    ///   - image: Their picture; none by default.
    ///   - colorSeed: What picks their avatar's colour; their fingerprint's digits by default.
    ///   - verifications: What was checked about them, in order; nothing by default.
    ///   - presence: Whether they're around; nothing by default.
    ///   - notice: A warning to show with them; none by default.
    public init(
        id: Fingerprint,
        name: String,
        profileName: String? = nil,
        claimedName: String? = nil,
        relationship: Relationship,
        isBlocked: Bool = false,
        image: ImageReference? = nil,
        colorSeed: String? = nil,
        verifications: [VerificationKind] = [],
        presence: Presence = .hidden,
        notice: SafetyNotice? = nil
    ) {
        self.id = id
        self.name = name
        self.profileName = profileName
        self.claimedName = claimedName
        self.relationship = relationship
        self.isBlocked = isBlocked
        self.image = image
        self.colorSeed = colorSeed ?? id.hexEncodedString()
        self.verifications = verifications
        self.presence = presence
        self.notice = notice
    }
}
