import NamusKitContacts
import NamusKitMessaging

/// What an inbox knows of people from the person's contacts: their names, who is a contact, and who is blocked.
///
/// People are keyed by the ID of the conversation with them, which a person's fingerprint makes, so a row, a group
/// member and a message's author look up the same way.
struct People: Sendable, Equatable {
    /// The contacts' names, as their contact shows them: the person's nickname for them, or the name they gave.
    private var contactNames: [Conversation.ID: String] = [:]
    /// The names people gave in the requests to become contacts that the person hasn't answered.
    private var requestNames: [Conversation.ID: String] = [:]
    /// The conversations that are with a contact.
    private(set) var contacts: Set<Conversation.ID> = []
    /// The conversations that are with someone the person blocked.
    private(set) var blocked: Set<Conversation.ID> = []

    /// Knows no one.
    init() {}

    /// Knows the people in a contact store's snapshot.
    init(_ snapshot: ContactStore.Snapshot) {
        for contact in snapshot.contacts {
            let id = Conversation.ID.direct(contact.id)
            contactNames[id] = contact.displayName
            contacts.insert(id)
        }
        for request in snapshot.requests {
            if let name = request.profile.name {
                requestNames[.direct(request.id)] = name
            }
        }
        blocked = Set(snapshot.blockedIDs.map { Conversation.ID.direct($0) })
    }

    /// The name to show for the person a conversation is with, or the author of a message: from their contact, else
    /// from their request; nil for someone the contacts don't know.
    func name(of person: Conversation.ID) -> String? {
        contactNames[person] ?? requestNames[person]
    }

    /// Whether the conversation is with someone the person blocked.
    func isBlocked(_ conversation: Conversation.ID) -> Bool {
        blocked.contains(conversation)
    }
}
