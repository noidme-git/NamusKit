import Foundation
import NamusKitGroups
import NamusKitMessaging

/// The name a row shows for a conversation, and for the people in it.
enum ConversationTitle {
    /// The most members a group without a name is called by.
    static let maximumNamedMembers = 4

    /// The conversation's name.
    ///
    /// - A conversation with one person: its own title, else the person's name from the contacts, else the first
    ///   digits of their fingerprint; never a name someone who isn't a contact gave themselves.
    /// - A group's: the group's name as its members last set it, else the conversation's own title, else its members'
    ///   names, the first few of them.
    static func title(of conversation: Conversation, people: People, group: GroupState?) -> String {
        switch conversation.id {
        case .direct:
            return nonBlank(conversation.title) ?? name(of: conversation.id, people: people)
        case .group:
            if let name = nonBlank(group?.name) ?? nonBlank(conversation.title) {
                return name
            }
            let names = conversation.participants
                .prefix(maximumNamedMembers)
                .map { name(of: .direct($0.fingerprint), people: people) }
            return names.formatted(.list(type: .and))
        }
    }

    /// The name of a person, given as the ID of the conversation with them: their name from the contacts, else the
    /// first sixteen digits of their fingerprint, as a contact without a name shows it.
    static func name(of person: Conversation.ID, people: People) -> String {
        if let name = people.name(of: person) {
            return name
        }
        switch person {
        case .direct(let fingerprint): return fingerprint.formatted(.short)
        case .group: return ""
        }
    }

    /// `text` when it holds more than white space; nil otherwise.
    static func nonBlank(_ text: String?) -> String? {
        guard let text, text.contains(where: { !$0.isWhitespace }) else { return nil }
        return text
    }
}
