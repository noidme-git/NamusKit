import Foundation
import NamusKitChatUI
import NamusKitUI
import SwiftUI

/// Everything an inbox's rows are made from, and the rows made from it.
///
/// A value, so the same content always makes the same rows: an ``InboxModel`` keeps one, changes a part of it as the
/// service, the app or the person changes something, and makes the rows again.
struct InboxContent {
    /// The conversations as the service lists them: the most recently active first.
    var summaries: [ConversationRecord.Summary] = []
    /// How the app names people, groups and subjects.
    var directory: any InboxDirectory
    /// What the person set on their conversations.
    var preferences = InboxPreferences()
    /// Who is around, or composing, in each conversation.
    var presences: [ConversationRecord.ID: Presence] = [:]
    /// The words the person started writing in each conversation, on one line.
    var drafts: [ConversationRecord.ID: String] = [:]
    /// The group conversations whose unread messages reply to one of the person's own.
    var replies: Set<ConversationRecord.ID> = []
    /// The moment the rows are made at, which decides whether a mute has ended.
    var date = Date.distantPast

    /// Content with nothing in it yet, named through `directory`.
    init(directory: any InboxDirectory) {
        self.directory = directory
    }

    /// The soonest end, after ``date``, of a timed mute on a conversation or on its person: when a row next stops
    /// showing muted; nil while no timed mute is on.
    func nextMuteEnd() -> Date? {
        summaries.lazy
            .flatMap { [$0.muteEnd, $0.personMuteEnd] }
            .compactMap(\.self)
            .filter { $0 > date && $0 != .distantFuture }
            .min()
    }

    /// Whether the main list shows `summary`'s conversation: it isn't archived or a request, and isn't hidden as a
    /// blocked person's.
    func isInMainList(_ summary: ConversationRecord.Summary, policy: InboxPolicy) -> Bool {
        !summary.conversation.isArchived && !summary.conversation.isRequest
            && !isHidden(summary.conversation, policy: policy)
    }

    /// Whether the policy keeps the conversation out of every list, as a blocked person's.
    func isHidden(_ conversation: ConversationRecord, policy: InboxPolicy) -> Bool {
        guard policy.hidesBlockedPeople, conversation.kind == .direct, let person = conversation.person else {
            return false
        }
        return directory.person(person).isBlocked
    }

    /// How many group conversations the directory has no group for, and so show by their titles.
    func groupConversationsWithoutGroups() -> Int {
        summaries.count { summary in
            summary.conversation.kind == .group && directory.group(summary.id) == nil
        }
    }

    /// The rows, in the order an inbox lists them: the pinned conversations first, the latest pinned at the top, then
    /// the others as the service lists them, the most recently active first. A blocked person's conversation has no
    /// row when the policy hides them.
    func rows(policy: InboxPolicy, preview: (MessageRecord) -> MessagePreview) -> [InboxRow] {
        var rows: [InboxRow] = []
        rows.reserveCapacity(summaries.count)
        for summary in summaries where !isHidden(summary.conversation, policy: policy) {
            rows.append(row(for: summary, preview: preview))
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
    ///
    /// A person's avatar is coloured by the seed the directory gives them, else by their ID's text, as the
    /// conversation screen colours their name and avatar, so they have one colour on every screen. A group's is
    /// coloured by its conversation's ID.
    func row(for summary: ConversationRecord.Summary, preview: (MessageRecord) -> MessagePreview) -> InboxRow {
        let conversation = summary.conversation
        let id = conversation.id
        let isGroup = conversation.kind == .group
        let person = isGroup ? nil : conversation.person.map { (id: $0, shown: directory.person($0)) }
        let lastItem = summary.lastMessage.map { message in
            ThreadSummary.LastItem(message, preview: preview(message), author: author(of: message, in: conversation))
        }
        let unreadCount = max(summary.unreadCount, 0)
        let muteEnd = summary.muteEnd(at: date)
        let thread = ThreadSummary(
            id: id.rawValue,
            title: ConversationTitle.title(of: conversation, directory: directory),
            image: isGroup ? directory.group(id)?.image : person?.shown.image,
            colorSeed: person.map { $0.shown.colorSeed ?? $0.id.rawValue },
            isGroup: isGroup,
            verifications: person?.shown.verifications ?? [],
            highlight: person?.shown.highlight,
            subject: conversation.subject.flatMap { directory.subject($0, in: id) },
            lastItem: lastItem,
            draft: drafts[id].map { Text(verbatim: $0) },
            unreadCount: unreadCount,
            isMarkedUnread: preferences.unreadMarks.contains(id),
            mentionsYou: isGroup && unreadCount > 0 && replies.contains(id),
            isMuted: muteEnd != nil,
            isPinned: !conversation.isArchived && preferences.pins.contains(id),
            presence: presences[id] ?? .hidden
        )
        return InboxRow(
            id: id,
            summary: thread,
            person: person?.id,
            subject: conversation.subject,
            muteEnd: muteEnd,
            isArchived: conversation.isArchived,
            isRequest: conversation.isRequest,
            isContact: person?.shown.isContact ?? false,
            claimedName: person.flatMap { ConversationTitle.nonBlank($0.shown.claimedName) }
        )
    }

    /// Who wrote a message, where the row names them: in a group, "You" for the person's own, and the name the
    /// directory gives the author for anyone else's; no one in a conversation with one person, or for a message
    /// deleted for everyone.
    func author(of message: MessageRecord, in conversation: ConversationRecord) -> Text? {
        guard conversation.kind == .group, !message.isDeleted else { return nil }
        if message.direction == .outgoing {
            return Words.you
        }
        return Text(verbatim: directory.person(message.key.author).name)
    }
}
