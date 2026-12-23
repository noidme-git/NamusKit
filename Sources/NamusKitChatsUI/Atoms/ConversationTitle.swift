import Foundation
import NamusKitChatUI

/// The name a row shows for a conversation.
enum ConversationTitle {
    /// The most members a group without a name is called by.
    static let maximumNamedMembers = 4

    /// The conversation's name.
    ///
    /// - A conversation with one person, whatever it's about: its own title, else the name the directory vouches for
    ///   the person; never a name they gave themselves.
    /// - A group's: the group's name from the directory, else the conversation's own title, else its members' names,
    ///   the first few of them.
    static func title(of conversation: ConversationRecord, directory: any InboxDirectory) -> String {
        switch conversation.kind {
        case .direct:
            if let title = nonBlank(conversation.title) {
                return title
            }
            return conversation.person.map { directory.person($0).name } ?? ""
        case .group:
            let group = directory.group(conversation.id)
            if let name = nonBlank(group?.name) ?? nonBlank(conversation.title) {
                return name
            }
            let names = (group?.members ?? [])
                .prefix(maximumNamedMembers)
                .map { directory.person($0).name }
            return names.formatted(.list(type: .and))
        }
    }

    /// `text` when it holds more than white space; nil otherwise.
    static func nonBlank(_ text: String?) -> String? {
        guard let text, text.contains(where: { !$0.isWhitespace }) else { return nil }
        return text
    }
}
