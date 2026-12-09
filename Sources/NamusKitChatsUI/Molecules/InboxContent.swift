import Foundation
import NamusKitGroups
import NamusKitMessaging
import NamusKitUI
import SwiftUI

/// Everything an inbox's rows are made from, and the rows made from it.
///
/// A value, so the same content always makes the same rows: an ``InboxModel`` keeps one, changes a part of it as a
/// store or the person changes something, and makes the rows again.
struct InboxContent {
    /// How rows are made from what the app passed in: the preview of a message, the picture of a conversation, and
    /// the group a conversation is the group's.
    struct Making {
        /// How a row shows a message.
        var preview: (Message) -> MessagePreview
        /// The picture of a conversation, or nil for initials.
        var image: (Conversation.ID) -> ImageReference?
        /// The group a conversation is the group's, for its name; nil for one that isn't a group's.
        var groupID: (Conversation.ID) -> GroupID?
    }

    /// The conversations as the message store lists them: the most recently active first.
    var summaries: [ConversationSummary] = []
    /// What the person's contacts say about people.
    var people = People()
    /// The person's groups, by their identifiers.
    var groups: [GroupID: GroupState] = [:]
    /// What the person set on their conversations.
    var preferences = InboxPreferences()
    /// Who is around, or composing, in each conversation.
    var presences: [Conversation.ID: Presence] = [:]
    /// The words the person started writing in each conversation, on one line.
    var drafts: [Conversation.ID: String] = [:]
    /// The group conversations whose unread messages reply to one of the person's own.
    var replies: Set<Conversation.ID> = []

    /// Keys groups by their identifiers.
    static func groupsByID(_ groups: [GroupState]) -> [GroupID: GroupState] {
        Dictionary(groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether the main list shows `summary`'s conversation: it isn't archived or a request, and isn't hidden as a
    /// blocked person's.
    func isInMainList(_ summary: ConversationSummary, policy: InboxPolicy) -> Bool {
        !summary.conversation.isArchived && !summary.conversation.isRequest && !isHidden(summary.id, policy: policy)
    }

    /// Whether the policy keeps the conversation out of every list, as a blocked person's.
    func isHidden(_ id: Conversation.ID, policy: InboxPolicy) -> Bool {
        policy.hidesBlockedPeople && people.isBlocked(id)
    }

    /// How many group conversations have no group among ``groups``, and so show by their titles or members.
    func groupConversationsWithoutGroups(_ making: Making) -> Int {
        summaries.count { summary in
            summary.id.kind == .group && making.groupID(summary.id).flatMap { groups[$0] } == nil
        }
    }

    /// The rows, in the order an inbox lists them: the pinned conversations first, the latest pinned at the top, then
    /// the others as the store lists them, the most recently active first. A blocked person's conversation has no
    /// row when the policy hides them.
    func rows(policy: InboxPolicy, making: Making) -> [InboxRow] {
        var rows: [InboxRow] = []
        rows.reserveCapacity(summaries.count)
        for summary in summaries where !isHidden(summary.id, policy: policy) {
            rows.append(row(for: summary, making: making))
        }
        let pinOrder = Dictionary(
            preferences.pins.enumerated().map { ($0.element, $0.offset) },
            uniquingKeysWith: { first, _ in first }
        )
        let pinned = rows
            .filter(\.summary.isPinned)
            .sorted { (pinOrder[$0.id] ?? .max) < (pinOrder[$1.id] ?? .max) }
        return pinned + rows.filter { !$0.summary.isPinned }
    }

    /// One conversation's row.
    func row(for summary: ConversationSummary, making: Making) -> InboxRow {
        let conversation = summary.conversation
        let id = conversation.id
        let group = making.groupID(id).flatMap { groups[$0] }
        let lastItem = summary.lastMessage.map { message in
            ThreadSummary.LastItem(
                message,
                preview: making.preview(message),
                author: author(of: message, in: conversation)
            )
        }
        let unreadCount = max(summary.unreadCount, 0)
        let thread = ThreadSummary(
            id: id.description,
            title: ConversationTitle.title(of: conversation, people: people, group: group),
            image: making.image(id),
            isGroup: conversation.kind == .group,
            lastItem: lastItem,
            draft: drafts[id].map { Text(verbatim: $0) },
            unreadCount: unreadCount,
            isMarkedUnread: preferences.unreadMarks.contains(id),
            mentionsYou: conversation.kind == .group && unreadCount > 0 && replies.contains(id),
            isMuted: conversation.isMuted,
            isPinned: !conversation.isArchived && preferences.pins.contains(id),
            presence: presences[id] ?? .hidden
        )
        return InboxRow(
            id: id,
            summary: thread,
            isArchived: conversation.isArchived,
            isRequest: conversation.isRequest,
            isContact: people.contacts.contains(id),
            claimedName: conversation.kind == .direct ? people.claimedName(of: id) : nil
        )
    }

    /// Who wrote a message, where the row names them: in a group, "You" for the person's own, and the author's
    /// contact name, else the start of their fingerprint, for anyone else's; no one in a conversation with one person,
    /// or for a message deleted for everyone.
    func author(of message: Message, in conversation: Conversation) -> Text? {
        guard conversation.kind == .group, !message.isDeleted else { return nil }
        if message.direction == .outgoing {
            return Words.you
        }
        return Text(verbatim: ConversationTitle.name(of: .direct(message.author), people: people))
    }
}
