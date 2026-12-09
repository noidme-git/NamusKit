import Foundation
import NamusKitMessaging
import NamusKitUI

/// One conversation as an inbox lists it: the ``NamusKitUI/ThreadSummary`` its row shows, and what the row's actions
/// need to know.
///
/// An ``InboxModel`` makes the rows from the message store, the person's contacts and groups, and their pins, unread
/// marks and folders, and makes them again whenever any of those changes. Identify a row by its conversation's ID:
///
/// ```swift
/// List(inbox.rows, selection: $inbox.selection) { row in
///     ConversationRow(row.summary) // a view that shows a ThreadSummary
///         .swipeActions { Button("Archive") { Task { try await inbox.archive(row.id) } } }
/// }
/// ```
public struct InboxRow: Sendable, Equatable, Identifiable {
    /// The conversation's ID. The summary's `id` is the same ID as text.
    public let id: Conversation.ID
    /// What the row shows: the conversation's name, its last message, its unread count and marks.
    public var summary: ThreadSummary
    /// Whether the person archived the conversation. Archived rows never show as pinned.
    public var isArchived: Bool
    /// Whether the conversation is a request someone the app doesn't know started, which the person hasn't accepted.
    public var isRequest: Bool
    /// Whether the conversation is with one person who is in the person's contacts.
    public var isContact: Bool
    /// When a mute the person set for a while ends; nil when the conversation isn't muted, or is muted until the
    /// person unmutes it.
    public var muteEnd: Date?

    /// Creates a row, for previews and tests; an ``InboxModel`` makes the rows it lists.
    ///
    /// - Parameters:
    ///   - id: The conversation's ID.
    ///   - summary: What the row shows.
    ///   - isArchived: Whether the person archived it; false by default.
    ///   - isRequest: Whether it's a request; false by default.
    ///   - isContact: Whether it's with one of the person's contacts; false by default.
    ///   - muteEnd: When a mute set for a while ends; none by default.
    public init(
        id: Conversation.ID,
        summary: ThreadSummary,
        isArchived: Bool = false,
        isRequest: Bool = false,
        isContact: Bool = false,
        muteEnd: Date? = nil
    ) {
        self.id = id
        self.summary = summary
        self.isArchived = isArchived
        self.isRequest = isRequest
        self.isContact = isContact
        self.muteEnd = muteEnd
    }

    /// Whether the row reads as unread: something in it is unread, or the person marked it so. It's what decides
    /// between "Mark as read" and "Mark as unread".
    public var isUnread: Bool {
        summary.unreadCount > 0 || summary.isMarkedUnread
    }

    /// Whether the conversation is a group's.
    public var isGroup: Bool {
        id.kind == .group
    }
}
