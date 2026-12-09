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
    /// The conversations as the message store lists them: the most recently active first.
    var summaries: [ConversationSummary] = []
    /// What the person's contacts say about people.
    var people = People()
    /// The person's groups, by the text of their identifiers, which their conversations are keyed by.
    var groups: [String: GroupState] = [:]
    /// What the person set on their conversations.
    var preferences = InboxPreferences()
    /// Who is around, or composing, in each conversation.
    var presences: [Conversation.ID: Presence] = [:]
    /// The words the person started writing in each conversation, on one line.
    var drafts: [Conversation.ID: String] = [:]
    /// The conversations whose unread messages reply to one of the person's own.
    var replies: Set<Conversation.ID> = []

    /// Keys groups by the text of their identifiers: a group's conversation is `.group(state.id.description)`.
    static func groupsByKey(_ groups: [GroupState]) -> [String: GroupState] {
        Dictionary(groups.map { ($0.id.description, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The rows, in the order an inbox lists them: the pinned conversations first, the latest pinned at the top, then
    /// the others as the store lists them, the most recently active first. A blocked person's conversation has no
    /// row when the policy hides them.
    func rows(
        policy: InboxPolicy,
        preview: (Message) -> MessagePreview,
        image: (Conversation.ID) -> ImageReference?
    ) -> [InboxRow] {
        var rows: [InboxRow] = []
        rows.reserveCapacity(summaries.count)
        for summary in summaries {
            if policy.hidesBlockedPeople, people.isBlocked(summary.id) {
                continue
            }
            rows.append(row(for: summary, preview: preview, image: image))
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
    func row(
        for summary: ConversationSummary,
        preview: (Message) -> MessagePreview,
        image: (Conversation.ID) -> ImageReference?
    ) -> InboxRow {
        let conversation = summary.conversation
        let id = conversation.id
        var group: GroupState?
        if case .group(let key) = id {
            group = groups[key]
        }
        let lastItem = summary.lastMessage.map { message in
            ThreadSummary.LastItem(message, preview: preview(message), author: author(of: message, in: conversation))
        }
        let unreadCount = max(summary.unreadCount, 0)
        let thread = ThreadSummary(
            id: id.description,
            title: ConversationTitle.title(of: conversation, people: people, group: group),
            image: image(id),
            isGroup: conversation.kind == .group,
            lastItem: lastItem,
            draft: drafts[id].map { Text(verbatim: $0) },
            unreadCount: unreadCount,
            isMarkedUnread: preferences.unreadMarks.contains(id),
            mentionsYou: unreadCount > 0 && replies.contains(id),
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
            muteEnd: conversation.isMuted ? preferences.muteEnds[id] : nil
        )
    }

    /// Who wrote a message, where the row names them: in a group, "You" for the person's own, and the author's name
    /// for anyone else's; no one in a conversation with one person, or for a message deleted for everyone.
    func author(of message: Message, in conversation: Conversation) -> Text? {
        guard conversation.kind == .group, !message.isDeleted else { return nil }
        if message.direction == .outgoing {
            return Words.you
        }
        return Text(verbatim: ConversationTitle.name(of: .direct(message.author), people: people))
    }
}
