import NamusKitUI

/// How an inbox shows a person: the name the app vouches for, their picture, what the app checked about them, and
/// where they stand with the person using the app.
///
/// An ``InboxDirectory`` gives one for everyone, someone the app has never met included.
///
/// Only ``name`` titles a row. A name someone gave themselves, which nobody checked, is ``claimedName``: the app sets
/// it only for someone it doesn't vouch for, by its one rule for strangers, and the row shows it marked as theirs,
/// beside the title, so nobody passes for a contact by calling themselves "Mum".
///
/// ```swift
/// let stranger = InboxPerson(name: "5f3a 91c2 07de 44b1", claimedName: "Mum")
/// ```
public struct InboxPerson: Sendable, Equatable {
    /// The name the app vouches for, such as a contact's, or the app's own words for someone it doesn't know.
    public var name: String
    /// Their picture; nil to show initials.
    public var image: ImageReference?
    /// What picks their avatar's colour where they have no picture; nil for their ID's text, as every screen picks it.
    public var colorSeed: String?
    /// What the app says was checked about them, such as their phone, each shown once after their name.
    public var verifications: [VerificationKind]
    /// One status the app shows after their name and its checks, such as "Top rated"; nil for none.
    public var highlight: Highlight?
    /// Whether they're in the person's contacts: what the ``InboxFilter/contacts`` filter shows, and nothing else.
    public var isContact: Bool
    /// Whether the person blocked them: their conversations are hidden while ``InboxPolicy/hidesBlockedPeople``.
    public var isBlocked: Bool
    /// The name they gave themselves, which the app doesn't vouch for; nil for none, or for someone the app names.
    public var claimedName: String?

    /// Creates how a person shows.
    ///
    /// - Parameters:
    ///   - name: The name the app vouches for.
    ///   - image: Their picture; none by default.
    ///   - colorSeed: What picks their avatar's colour; their ID's text by default.
    ///   - verifications: What was checked about them; none by default.
    ///   - highlight: One status shown after their name; none by default.
    ///   - isContact: Whether they're in the person's contacts; false by default.
    ///   - isBlocked: Whether the person blocked them; false by default.
    ///   - claimedName: The name they gave themselves, for someone the app doesn't vouch for; none by default.
    public init(
        name: String,
        image: ImageReference? = nil,
        colorSeed: String? = nil,
        verifications: [VerificationKind] = [],
        highlight: Highlight? = nil,
        isContact: Bool = false,
        isBlocked: Bool = false,
        claimedName: String? = nil
    ) {
        self.name = name
        self.image = image
        self.colorSeed = colorSeed
        self.verifications = verifications
        self.highlight = highlight
        self.isContact = isContact
        self.isBlocked = isBlocked
        self.claimedName = claimedName
    }
}
