import NamusKitUI

/// Someone composing something in the conversation now, as its typing indicator and title show them.
///
/// The app passes what its transport hears to ``ConversationModel/updateComposing(_:by:)``, and words the indicator
/// itself, such as "Asha is typing" or "Asha is recording audio".
public struct ComposingAuthor: Sendable, Hashable, Identifiable {
    /// Who is composing.
    public var author: AuthorSummary
    /// What they're composing: words, a voice clip, or media.
    public var kind: Presence.Composing

    /// The author's identifier: one person composes one thing at a time.
    public var id: String {
        author.id
    }

    /// Creates someone composing.
    ///
    /// - Parameters:
    ///   - author: Who is composing.
    ///   - kind: What they're composing.
    public init(author: AuthorSummary, kind: Presence.Composing) {
        self.author = author
        self.kind = kind
    }
}
