import NamusKitIdentity

/// How the app shows the people in a conversation, each known by the fingerprint NamusKitMessaging keys them by, and
/// which of them is the person viewing.
///
/// NamusKitMessaging knows people by their fingerprints and knows nothing of names or pictures; the app does. A
/// directory is asked about the author of every message the screen shows, and about everyone composing, on the main
/// actor, so make it a snapshot the app keeps current, such as a value made from its contacts, and give the
/// ``ConversationModel`` a new one when a name or a picture changes.
///
/// ```swift
/// struct People: PeopleDirectory {
///     var you: Fingerprint
///     var names: [Fingerprint: String]
///
///     func author(_ person: Fingerprint) -> AuthorSummary {
///         let name = person == you ? String(localized: "You") : names[person] ?? person.formatted(.short)
///         return AuthorSummary(id: person, name: name)
///     }
/// }
/// ```
public protocol PeopleDirectory: Sendable {
    /// The fingerprint of the person viewing: the messages they send, and the reactions they give, are theirs.
    var you: Fingerprint { get }

    /// How to show the person with fingerprint `person`, the person viewing included.
    ///
    /// The kit gives the summary `person` as its ``AuthorSummary/id``, whatever the directory set, so a message from
    /// someone always ends their typing indicator.
    func author(_ person: Fingerprint) -> AuthorSummary
}

extension PeopleDirectory {
    /// How to show the person with fingerprint `person`, identified by it: what every part of the kit shows.
    func summary(of person: Fingerprint) -> AuthorSummary {
        var summary = author(person)
        summary.id = person
        return summary
    }
}
