import Foundation

/// Which conversations an inbox shows: the main list, a part of it, the archive, the requests, or one of the person's
/// folders.
///
/// Archived conversations and requests are kept out of every filter but their own, so the main list holds only the
/// conversations the person keeps up with. A filter bar shows ``InboxModel/filters``, each named by
/// ``InboxModel/title(for:)``; an "Archived" row or a "Requests" row opens the other two. Which of the kit's filters
/// the bar offers is the app's choice, in ``InboxPolicy/standardFilters``.
///
/// ```swift
/// inbox.filter = .unread
/// let archived = inbox.rows(matching: .archived)
/// ```
public enum InboxFilter: Sendable, Hashable {
    /// Every conversation but archived ones and requests.
    case all
    /// The conversations of ``all`` with something unread, or that the person marked unread.
    case unread
    /// The groups' conversations of ``all``.
    case groups
    /// The conversations of ``all`` with one person who is in the person's contacts.
    case contacts
    /// The conversations the person archived.
    case archived
    /// The conversations someone the app doesn't know yet started, which the person hasn't accepted.
    case requests
    /// The conversations of ``all`` in one of the person's folders.
    case folder(InboxFolder.ID)

    /// Whether it's one of the kit's filters a filter bar offers: all, unread, contacts or groups.
    var isStandard: Bool {
        switch self {
        case .all, .unread, .contacts, .groups: true
        case .archived, .requests, .folder: false
        }
    }

    /// The filter's name for logs: never a folder's own name.
    var logName: String {
        switch self {
        case .all: "all"
        case .unread: "unread"
        case .groups: "groups"
        case .contacts: "contacts"
        case .archived: "archived"
        case .requests: "requests"
        case .folder: "folder"
        }
    }
}
