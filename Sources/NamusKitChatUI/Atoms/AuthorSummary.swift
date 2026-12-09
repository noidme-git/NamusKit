import NamusKitUI

/// Who wrote a message, or is composing one, as a conversation shows them: a name, a picture and a colour.
///
/// NamusKitMessaging knows people only by their fingerprints; the app knows their names. It makes these through its
/// ``PeopleDirectory``, for the person viewing too, whose own name it may give as "You" in their language.
///
/// ```swift
/// AuthorSummary(id: fingerprint.hexEncodedString(), name: contact.name, image: ImageReference(id: contact.photoID))
/// ```
public struct AuthorSummary: Sendable, Hashable, Identifiable {
    /// The app's identifier for the person, the same for everything they write, such as their fingerprint in
    /// hexadecimal. The kit's logs write it only redacted.
    public var id: String
    /// The name to show, as it is. A `String`, not a `Text`, since the views make initials from it.
    public var name: String
    /// What picks the person's colour: the seed the app gives their avatar, so their name has the same colour in
    /// quotes, in a group's messages and on their avatar. The kit's logs never write it.
    public var colorSeed: String
    /// The person's picture; nil to show initials.
    public var image: ImageReference?

    /// Creates an author's summary.
    ///
    /// - Parameters:
    ///   - id: The app's identifier for the person.
    ///   - name: The name to show.
    ///   - colorSeed: What picks the person's colour; the identifier by default.
    ///   - image: The person's picture; none by default.
    public init(id: String, name: String, colorSeed: String? = nil, image: ImageReference? = nil) {
        self.id = id
        self.name = name
        self.colorSeed = colorSeed ?? id
        self.image = image
    }
}
