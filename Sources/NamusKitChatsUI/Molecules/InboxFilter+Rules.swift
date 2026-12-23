import NamusKitChatUI

extension InboxFilter {
    /// Whether the filter shows `row`.
    ///
    /// - Parameters:
    ///   - row: A row of the inbox.
    ///   - folder: The conversations in the folder a ``folder(_:)`` filter shows; ignored by the other filters.
    func includes(_ row: InboxRow, folder: Set<ConversationRecord.ID> = []) -> Bool {
        switch self {
        case .archived:
            return row.isArchived && !row.isRequest
        case .requests:
            return row.isRequest
        case .all, .unread, .groups, .contacts, .folder, .custom:
            guard !row.isArchived, !row.isRequest else { return false }
        }
        switch self {
        case .unread: return row.isUnread
        case .groups: return row.isGroup
        case .contacts: return row.isContact
        case .folder: return folder.contains(row.id)
        case .custom(_, _, let matches): return matches(row)
        case .all, .archived, .requests: return true
        }
    }
}

/// The numbers an app shows for its inbox elsewhere, such as on a tab.
enum InboxCounts {
    /// The conversations an app's tab or icon counts: those of the main list with something unread, or marked unread,
    /// that aren't muted; and any muted or archived group with an unread reply to the person, as a reply still calls
    /// for them. Requests never count.
    static func badgeCount(of rows: [InboxRow]) -> Int {
        rows.count { row in
            guard !row.isRequest else { return false }
            if row.summary.mentionsYou {
                return true
            }
            return !row.isArchived && !row.summary.isMuted && row.isUnread
        }
    }

    /// How many conversations of the main list are pinned: the pins the pin limit counts.
    static func shownPinCount(of rows: [InboxRow]) -> Int {
        rows.count { $0.summary.isPinned && !$0.isRequest }
    }
}
