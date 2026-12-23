import Foundation
import NamusKitChatUI

/// The name a row shows for a conversation.
enum ConversationTitle {
    /// The most members a group without a name is called by; past them, its title says how many others it has.
    static let maximumNamedMembers = 4

    /// The conversation's name, in `locale`.
    ///
    /// - A conversation with one person, whatever it's about: its own title, else the name the directory vouches for
    ///   the person; never a name they gave themselves.
    /// - A group's: the group's name from the directory, else the conversation's own title, else its members' names:
    ///   every one of up to four, and past four the first four and how many others, "Ana, Ben, Cleo, Dev and 2
    ///   others", in the locale's way of listing.
    static func title(
        of conversation: ConversationRecord,
        directory: any InboxDirectory,
        locale: Locale = .autoupdatingCurrent
    ) -> String {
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
            let members = group?.members ?? []
            var names = members.prefix(maximumNamedMembers).map { directory.person($0).name }
            let othersCount = members.count - names.count
            if othersCount > 0 {
                var others = Words.others(othersCount)
                others.locale = locale
                names.append(String(localized: others))
            }
            return names.formatted(.list(type: .and).locale(locale))
        }
    }

    /// `text` when it holds more than white space; nil otherwise.
    static func nonBlank(_ text: String?) -> String? {
        guard let text, text.contains(where: { !$0.isWhitespace }) else { return nil }
        return text
    }
}
