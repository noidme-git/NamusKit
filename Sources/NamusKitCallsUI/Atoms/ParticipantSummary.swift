import NamusKitUI

/// How a call shows someone on it: their name, their picture and the colour of their avatar.
///
/// A ``ParticipantDirectory`` makes it from what the app knows of people, such as its contacts.
///
/// ```swift
/// ParticipantSummary(name: contact.displayName, colorSeed: contact.id.description)
/// ```
public struct ParticipantSummary: Sendable, Hashable {
    /// The name to show, as it is. A `String`, not a `Text`, since the views make initials from it. The kit's logs
    /// never write it.
    public var name: String
    /// Their picture; nil to show initials.
    public var image: ImageReference?
    /// What picks their avatar's colour: the same seed the app gives their avatar everywhere. The kit's logs never
    /// write it.
    public var colorSeed: String

    /// Creates a summary.
    ///
    /// - Parameters:
    ///   - name: The name to show.
    ///   - colorSeed: What picks their avatar's colour, such as a stable identifier.
    ///   - image: Their picture; none by default.
    public init(name: String, colorSeed: String, image: ImageReference? = nil) {
        self.name = name
        self.colorSeed = colorSeed
        self.image = image
    }
}
