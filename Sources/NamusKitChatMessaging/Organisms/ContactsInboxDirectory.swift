import NamusKitChatUI
import NamusKitChatsUI
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitUI

/// How an inbox names people from the person's NamusKitContacts contacts, and groups from their members: a snapshot,
/// made again when the contacts or a group's members change.
///
/// - **People.** Everyone is named by NamusKitContacts' one rule, `PersonName`: a contact by their contact's name,
///   anyone else by the start of their fingerprint, with the name they gave in a request kept apart as theirs. A
///   contact is in the contacts filter, and someone blocked is hidden as the inbox's policy says. What the app checked
///   about a contact, and one status after their name, are the app's to say.
/// - **Groups.** A group's conversation is titled by its members, the person using the app left out, unless it has a
///   title of its own.
/// - **Subjects.** What a conversation about a subject is about is the app's to say.
struct ContactsInboxDirectory: InboxDirectory {
    /// The app's words for what a person's row shows beyond their name.
    struct Marks: Sendable {
        /// What the app checked about a contact, shown after their name.
        var verifications: @Sendable (Contact) -> [VerificationKind]
        /// One status the app shows after a person's name and its checks.
        var highlight: @Sendable (PersonID) -> Highlight?
        /// What a subject is, as a row about it shows it.
        var subject: @Sendable (ConversationRecord.Subject, ConversationRecord.ID) -> ThreadSummary.Subject?

        /// No marks and no subject lines.
        static let none = Marks(verifications: { _ in [] }, highlight: { _ in nil }, subject: { _, _ in nil })
    }

    /// The contacts, by the person their fingerprint names.
    private var contacts: [PersonID: Contact] = [:]
    /// The names people gave in the requests the person hasn't answered.
    private var requestNames: [PersonID: String] = [:]
    /// The people the person blocked.
    private var blocked: Set<PersonID> = []
    /// Each group's other members, by its conversation.
    private var groups: [ConversationRecord.ID: [PersonID]]
    private let marks: Marks

    /// A directory of the people in a contact store's snapshot, and of the groups' other members.
    ///
    /// - Parameters:
    ///   - snapshot: The person's contacts, requests and blocks.
    ///   - groups: Each group's other members, by its conversation, the person using the app left out.
    ///   - marks: The app's words for what a row shows beyond a name.
    init(
        _ snapshot: ContactStore.Snapshot = ContactStore.Snapshot(),
        groups: [ConversationRecord.ID: [PersonID]] = [:],
        marks: Marks = .none
    ) {
        for contact in snapshot.contacts {
            contacts[PersonID(contact.id)] = contact
        }
        for request in snapshot.requests {
            requestNames[PersonID(request.id)] = request.profile.name
        }
        blocked = Set(snapshot.blockedIDs.map(PersonID.init))
        self.groups = groups
        self.marks = marks
    }

    func person(_ id: PersonID) -> InboxPerson {
        let highlight = marks.highlight(id)
        if let contact = contacts[id] {
            return InboxPerson(
                name: PersonName(contact).name,
                verifications: marks.verifications(contact),
                highlight: highlight,
                isContact: true,
                isBlocked: blocked.contains(id)
            )
        }
        // Every person a NamusKitMessaging conversation names is named by their fingerprint.
        let name = Fingerprint(id).map { PersonName(stranger: $0, claimedName: requestNames[id]) }
        return InboxPerson(
            name: name?.name ?? "",
            highlight: highlight,
            isBlocked: blocked.contains(id),
            claimedName: name?.claimedName
        )
    }

    func group(_ id: ConversationRecord.ID) -> InboxGroup? {
        groups[id].map { InboxGroup(members: $0) }
    }

    func subject(_ subject: ConversationRecord.Subject, in id: ConversationRecord.ID) -> ThreadSummary.Subject? {
        marks.subject(subject, id)
    }
}
