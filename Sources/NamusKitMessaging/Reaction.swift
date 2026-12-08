import Foundation
import NamusKitIdentity

/// One person's reaction to a message, such as "👍". A person has at most one reaction to a message: a new one
/// replaces theirs.
public struct Reaction: Sendable, Hashable {
    /// The fingerprint of whoever reacted.
    public var author: Fingerprint

    /// The reaction, usually one emoji.
    public var emoji: String

    /// When they reacted, by their clock. Of two reactions from one person, the later one counts.
    public var date: Date

    /// Creates a reaction.
    public init(author: Fingerprint, emoji: String, date: Date) {
        self.author = author
        self.emoji = emoji
        self.date = date
    }
}
