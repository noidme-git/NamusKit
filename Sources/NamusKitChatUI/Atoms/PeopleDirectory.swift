import NamusKitMessaging

/// How the app shows the people in a conversation: who wrote each message, and which reactions are the person
/// viewing's.
///
/// NamusKitMessaging keys people by their fingerprints and knows nothing of names or pictures; the app does. A
/// directory is asked about every message the screen shows, on the main actor, so make it a snapshot the app keeps
/// current, such as a value made from its contacts, and give the ``ConversationModel`` a new one when a name or a
/// picture changes.
///
/// ```swift
/// struct People: PeopleDirectory {
///     var you: Fingerprint
///     var names: [Fingerprint: String]
///
///     func author(of message: Message) -> AuthorSummary {
///         let id = message.author.hexEncodedString()
///         if message.author == you {
///             return AuthorSummary(id: id, name: String(localized: "You"))
///         }
///         return AuthorSummary(id: id, name: names[message.author] ?? message.author.formatted(.short))
///     }
///
///     func isYours(_ reaction: Reaction) -> Bool {
///         reaction.author == you
///     }
/// }
/// ```
public protocol PeopleDirectory: Sendable {
    /// How to show whoever wrote `message`, the person viewing included.
    ///
    /// Give the same ``AuthorSummary/id`` for every message one person wrote, and pass that same author to
    /// ``ConversationModel/updateComposing(_:by:)``, so a message from someone ends their typing indicator.
    func author(of message: Message) -> AuthorSummary

    /// Whether the person viewing gave `reaction`.
    func isYours(_ reaction: Reaction) -> Bool
}
