import NamusKitChatUI
import NamusKitCore
import NamusKitUI

/// How the app names who and what its conversations are with and about: each person, each group, and each subject,
/// by the app's own identifiers.
///
/// The ``InboxService`` knows people only by their identifiers; the app knows their names, pictures and checks. An
/// ``InboxModel`` asks the directory about every row it makes, on the main actor, so make it a snapshot the app keeps
/// current, such as a value made from its contacts and groups, and give the model a new one
/// (``InboxModel/directory``) when a name, a picture, a contact, a block, a group or a subject changes.
///
/// ```swift
/// struct Directory: InboxDirectory {
///     var contacts: [PersonID: String]
///     var groups: [ConversationRecord.ID: InboxGroup]
///
///     func person(_ id: PersonID) -> InboxPerson {
///         guard let name = contacts[id] else {
///             return InboxPerson(name: String(localized: "Someone new"))
///         }
///         return InboxPerson(name: name, isContact: true)
///     }
///
///     func group(_ id: ConversationRecord.ID) -> InboxGroup? {
///         groups[id]
///     }
///
///     func subject(_ subject: ConversationRecord.Subject, in id: ConversationRecord.ID) -> ThreadSummary.Subject? {
///         nil
///     }
/// }
/// ```
public protocol InboxDirectory: Sendable {
    /// How to show `id`: the name the app vouches for, and what else it knows of them.
    ///
    /// Every person has one, someone the app has never met included, so the app words an unknown person its own way
    /// and the kit adds no word of its own.
    func person(_ id: PersonID) -> InboxPerson

    /// How to show the group a conversation is with; nil for a conversation that isn't a group's, or a group the app
    /// knows nothing of, which is titled by the conversation's own title.
    func group(_ id: ConversationRecord.ID) -> InboxGroup?

    /// What `subject` is, as the row of a conversation about it shows it: its title and picture; nil to show no
    /// subject line.
    func subject(_ subject: ConversationRecord.Subject, in id: ConversationRecord.ID) -> ThreadSummary.Subject?
}
