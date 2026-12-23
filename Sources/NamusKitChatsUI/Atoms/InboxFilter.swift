import Foundation
import SwiftUI

/// Which conversations an inbox shows: the main list, a part of it, the archive, the requests, one of the person's
/// folders, or one of the app's own filters.
///
/// Archived conversations and requests are kept out of every filter but their own, so the main list holds only the
/// conversations the person keeps up with. A filter bar shows ``InboxModel/filters``, each named by
/// ``InboxModel/title(for:)``; an "Archived" row or a "Requests" row opens the other two. Which of the kit's filters
/// the bar offers is the app's choice, in ``InboxPolicy/standardFilters``, and so are its own, in
/// ``InboxModel/customFilters``.
///
/// ```swift
/// inbox.filter = .unread
/// let archived = inbox.rows(matching: .archived)
/// let selling = InboxFilter.custom(id: "selling", title: Text("Selling"), matches: { $0.subject != nil })
/// ```
///
/// Two filters are equal when they're the same case for the same folder, or the app's filters of the same ID,
/// whatever their titles and rules.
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
    /// A filter the app defines: an ID that tells it from the app's other filters, its name on the filter bar, and
    /// which conversations of ``all`` it shows, such as those about things the person sells.
    case custom(id: String, title: Text, matches: @Sendable (InboxRow) -> Bool)

    /// Whether two filters are the same: the same case, for the same folder or with the same ID.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.identity == rhs.identity
    }

    /// Hashes what makes the filter the one it is: its case, and its folder's ID or its own.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(identity)
    }

    /// What tells filters apart: an app's filter by its ID alone, as its title and rule hold no identity.
    private enum Identity: Hashable {
        case all, unread, groups, contacts, archived, requests
        case folder(InboxFolder.ID)
        case custom(String)
    }

    private var identity: Identity {
        switch self {
        case .all: .all
        case .unread: .unread
        case .groups: .groups
        case .contacts: .contacts
        case .archived: .archived
        case .requests: .requests
        case .folder(let id): .folder(id)
        case .custom(let id, _, _): .custom(id)
        }
    }

    /// Whether it's one of the kit's filters a filter bar offers: all, unread, contacts or groups.
    var isStandard: Bool {
        switch self {
        case .all, .unread, .contacts, .groups: true
        case .archived, .requests, .folder, .custom: false
        }
    }

    /// The filter's name for logs: never a folder's own name, nor an app's filter's ID or title.
    var logName: String {
        switch self {
        case .all: "all"
        case .unread: "unread"
        case .groups: "groups"
        case .contacts: "contacts"
        case .archived: "archived"
        case .requests: "requests"
        case .folder: "folder"
        case .custom: "custom"
        }
    }
}
