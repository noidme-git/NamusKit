import NamusKitUI

/// How a call shows someone on it: their name, their picture, the colour of their avatar, and whether the app knows
/// them.
///
/// A ``ParticipantDirectory`` makes it for the people the app knows, such as its contacts:
///
/// ```swift
/// ParticipantSummary(name: PersonName(contact).name, colorSeed: contact.id.description)
/// ```
///
/// Everyone else is named only by what nobody can fake: by the directory, such as by the start of their key's
/// fingerprint, else by the models, by a phone number or email address handle as it is, else "Unknown". A name such a
/// caller gave their call is their claim, kept apart as ``claimedName``: shown as the name, a stranger could pass for
/// a contact by calling themselves the same. Mark someone who isn't ``isKnown``, such as with "Not in your contacts",
/// and show their claimed name, if any, as theirs, such as "~Mum".
public struct ParticipantSummary: Sendable, Hashable {
    /// The name to show, as it is: the app's name for them, or for someone it doesn't know, what the directory names
    /// them by, such as the start of their fingerprint, else their phone number or email address, else "Unknown".
    /// Never a name the caller gave. A `String`, not a `Text`, since the views make initials from it. The kit's logs
    /// never write it.
    public var name: String
    /// Their picture; nil to show initials.
    public var image: ImageReference?
    /// What picks their avatar's colour: the same seed the app gives their avatar everywhere. The kit's logs never
    /// write it.
    public var colorSeed: String
    /// Whether the app's ``ParticipantDirectory`` knows them, so ``name`` is the app's own name for them.
    public var isKnown: Bool
    /// The name someone the app doesn't know gave their call, cleaned of hidden and reordering characters; nil for
    /// someone the app knows, or a call without one.
    ///
    /// Nobody checked it, so show it marked as the caller's own, beside ``name``, never as the name itself. The kit's
    /// logs never write it.
    public var claimedName: String?

    /// Creates a summary: of someone the app knows, by default, as a ``ParticipantDirectory`` makes them.
    ///
    /// - Parameters:
    ///   - name: The name to show.
    ///   - colorSeed: What picks their avatar's colour, such as a stable identifier.
    ///   - image: Their picture; none by default.
    ///   - isKnown: Whether the app knows them; true by default. The models make the summaries of people it doesn't
    ///     know; pass false for a preview of one.
    ///   - claimedName: The name someone the app doesn't know gave their call; none by default, and always none for
    ///     someone it knows.
    public init(
        name: String,
        colorSeed: String,
        image: ImageReference? = nil,
        isKnown: Bool = true,
        claimedName: String? = nil
    ) {
        self.name = name
        self.colorSeed = colorSeed
        self.image = image
        self.isKnown = isKnown
        self.claimedName = isKnown ? nil : claimedName
    }
}
