import NamusKitCore

/// How the app shows the people in a conversation, each known by the app's own identifier for them, and which of them
/// is the person viewing.
///
/// The ``ConversationService`` knows people only by their identifiers; the app knows their names and pictures. A
/// directory is asked about the author of every message the screen shows, and about everyone composing, on the main
/// actor, so make it a snapshot the app keeps current, such as a value made from its contacts, and give the
/// ``ConversationModel`` a new one when a name or a picture changes.
///
/// ```swift
/// struct People: PeopleDirectory {
///     var you: PersonID
///     var names: [PersonID: String]
///
///     func author(_ person: PersonID) -> AuthorSummary {
///         let name = person == you ? String(localized: "You") : names[person, default: String(localized: "Someone")]
///         return AuthorSummary(id: person, name: name)
///     }
/// }
/// ```
public protocol PeopleDirectory: Sendable {
    /// The person viewing: the messages they send, and the reactions they give, are theirs.
    var you: PersonID { get }

    /// How to show `person`, the person viewing included.
    ///
    /// The kit gives the summary `person` as its ``AuthorSummary/id``, whatever the directory set, so a message from
    /// someone always ends their typing indicator.
    func author(_ person: PersonID) -> AuthorSummary
}

extension PeopleDirectory {
    /// How to show `person`, identified by them: what every part of the kit shows.
    func summary(of person: PersonID) -> AuthorSummary {
        var summary = author(person)
        summary.id = person
        return summary
    }
}
