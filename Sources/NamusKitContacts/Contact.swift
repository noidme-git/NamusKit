import Foundation
import NamusKitIdentity

/// Someone in the app's contacts: their public identity, what they share about themselves, and what you know of them.
///
/// A contact's ``id`` is the fingerprint of their public identity, so one person is one contact whatever carried their
/// invite or messages, and anything an app keeps about them can be keyed by it. Someone with new keys is someone new
/// until you check otherwise.
///
/// ```swift
/// Text(contact.displayName)
/// let sealed = try contact.publicIdentity.agreementKey.seal(message)
/// ```
public struct Contact: Identifiable, Sendable, Hashable {
    /// The fingerprint of their public identity.
    public let id: Fingerprint

    /// Their public identity: the keys that check their signatures and that messages to them are sealed to.
    public let publicIdentity: PublicIdentity

    /// What they share about themselves, as their latest invite, request or acceptance said.
    public var profile: Profile

    /// A name you gave them, shown instead of their own, on this device only; nil for none. It's cleaned like the names
    /// in a ``Profile``.
    public var nickname: String? {
        didSet { nickname = NameCleaning.clean(nickname) }
    }

    /// Whether you've checked that these keys are theirs: by comparing your ``SafetyNumber`` with them, or by scanning
    /// their invite from their own screen, in person.
    public var isVerified: Bool

    /// When they became a contact.
    public let dateAdded: Date

    /// Creates a contact.
    ///
    /// - Parameters:
    ///   - publicIdentity: Their public identity.
    ///   - profile: What they share about themselves, such as the profile in their invite.
    ///   - nickname: A name you gave them; cleaned like profile names.
    ///   - isVerified: Whether you've checked that the keys are theirs. False by default.
    ///   - dateAdded: When they became a contact; now by default.
    public init(
        publicIdentity: PublicIdentity,
        profile: Profile = Profile(),
        nickname: String? = nil,
        isVerified: Bool = false,
        dateAdded: Date = Date()
    ) {
        id = publicIdentity.fingerprint
        self.publicIdentity = publicIdentity
        self.profile = profile
        self.nickname = NameCleaning.clean(nickname)
        self.isVerified = isVerified
        self.dateAdded = dateAdded
    }

    /// The name to show for them: your nickname for them, else the name they gave, else the first sixteen digits of
    /// their fingerprint.
    public var displayName: String {
        nickname ?? profile.name ?? id.formatted(.short)
    }
}
