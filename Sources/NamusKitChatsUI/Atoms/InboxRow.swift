import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitUI

/// One conversation as an inbox lists it: the ``NamusKitUI/ThreadSummary`` its row shows, and what the row's actions
/// need to know.
///
/// An ``InboxModel`` makes the rows from the service's list, the app's directory, and the person's pins, unread marks
/// and folders, and makes them again whenever any of those changes. Identify a row by its conversation's ID:
///
/// ```swift
/// List(inbox.rows, selection: $inbox.selection) { row in
///     ListRow(row.summary.title)
///         .swipeActions { Button("Archive") { Task { try await inbox.archive(row.id) } } }
/// }
/// ```
///
/// A row is titled only by the name the app vouches for. The name someone gave themselves, which nobody checked, is
/// ``claimedName``, for the view to show marked as theirs, so nobody passes for a contact by calling themselves "Mum".
public struct InboxRow: Sendable, Equatable, Identifiable {
    /// The conversation's ID. The summary's `id` is its text.
    public let id: ConversationRecord.ID
    /// What the row shows: the conversation's name, its last message, its unread count and marks.
    public var summary: ThreadSummary
    /// The other person, in a conversation with one person; nil in a group's.
    public var person: PersonID?
    /// What the conversation is about; nil for one about nothing in particular.
    public var subject: ConversationRecord.Subject?
    /// When the mute on the conversation, or on its person, ends: the later of the two, `Date.distantFuture` for one
    /// until it's unmuted; nil while neither is muted. The summary shows it muted, and offers Unmute, until then.
    public var muteEnd: Date?
    /// Whether the person archived the conversation. Archived rows never show as pinned.
    public var isArchived: Bool
    /// Whether the conversation is a request someone the app doesn't know started, which the person hasn't accepted.
    public var isRequest: Bool
    /// Whether the conversation is with one person who is in the person's contacts: what the
    /// ``InboxFilter/contacts`` filter shows.
    public var isContact: Bool
    /// The name the other person gave themselves, which the app doesn't vouch for; nil for a group, or for someone
    /// the app names.
    ///
    /// Nobody checked it, so show it marked as theirs, such as "~Ana" beside the title, and never as the title itself.
    public var claimedName: String?

    /// Creates a row, for SwiftUI previews and tests; an ``InboxModel`` makes the rows it lists.
    ///
    /// - Parameters:
    ///   - id: The conversation's ID.
    ///   - summary: What the row shows.
    ///   - person: The other person, in a conversation with one person; none by default.
    ///   - subject: What the conversation is about; nothing in particular by default.
    ///   - muteEnd: When its mute ends; not muted by default.
    ///   - isArchived: Whether the person archived it; false by default.
    ///   - isRequest: Whether it's a request; false by default.
    ///   - isContact: Whether it's with one of the person's contacts; false by default.
    ///   - claimedName: The name the other person gave themselves; none by default.
    public init(
        id: ConversationRecord.ID,
        summary: ThreadSummary,
        person: PersonID? = nil,
        subject: ConversationRecord.Subject? = nil,
        muteEnd: Date? = nil,
        isArchived: Bool = false,
        isRequest: Bool = false,
        isContact: Bool = false,
        claimedName: String? = nil
    ) {
        self.id = id
        self.summary = summary
        self.person = person
        self.subject = subject
        self.muteEnd = muteEnd
        self.isArchived = isArchived
        self.isRequest = isRequest
        self.isContact = isContact
        self.claimedName = claimedName
    }

    /// Whether the row reads as unread: something in it is unread, or the person marked it so. It's what decides
    /// between "Mark as read" and "Mark as unread".
    public var isUnread: Bool {
        summary.unreadCount > 0 || summary.isMarkedUnread
    }

    /// Whether the conversation is a group's.
    public var isGroup: Bool {
        summary.isGroup
    }
}
