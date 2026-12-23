import Foundation
import SwiftUI

/// The kit's own words, from its String Catalog.
enum Words {
    /// "You", naming the person as the author of their own message in a group's row.
    static var you: Text {
        Text(
            "You",
            bundle: #bundle,
            comment: "The author of the person's own last message in a group's inbox row: You: See you at 8."
        )
    }

    /// "N others", the last part of the title of a group without a name past its first four members' names: Ana,
    /// Ben, Cleo, Dev and 2 others. Its catalogue entry varies by plural: "1 other".
    static func others(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) others",
            bundle: #bundle,
            comment: "After an unnamed group's first four names, how many more: Ana, Ben, Cleo, Dev and 2 others."
        )
    }

    /// The name a filter bar shows for a standard filter; nil for a folder, which has the person's own name, and for
    /// one of the app's filters, which has the app's.
    static func title(of filter: InboxFilter) -> Text? {
        switch filter {
        case .all:
            Text("All", bundle: #bundle, comment: "Inbox filter: every conversation but archived ones and requests.")
        case .unread:
            Text("Unread", bundle: #bundle, comment: "Inbox filter: the conversations with something unread.")
        case .groups:
            Text("Groups", bundle: #bundle, comment: "Inbox filter: only groups' conversations.")
        case .contacts:
            Text("Contacts", bundle: #bundle, comment: "Inbox filter: conversations with people in the contacts.")
        case .archived:
            Text("Archived", bundle: #bundle, comment: "Inbox list: the conversations the person archived.")
        case .requests:
            Text("Requests", bundle: #bundle, comment: "Inbox list: conversations started by people not known yet.")
        case .folder, .custom:
            nil
        }
    }
}
