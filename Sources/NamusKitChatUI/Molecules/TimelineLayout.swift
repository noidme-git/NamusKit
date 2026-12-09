import Foundation
import NamusKitMessaging
import NamusKitUI

/// Lays a conversation's messages out as its timeline: a day's start before its first message, the unread line above
/// the first unread one, each message joined to its run, its author named where a group's bubble names them, and its
/// quote resolved.
struct TimelineLayout {
    /// When messages run together.
    var runPolicy: RunPolicy
    /// The calendar whose days the timeline starts.
    var calendar: Calendar
    /// Whether the conversation is a group's, whose bubbles name their authors.
    var isGroup: Bool
    /// How the app shows the conversation's people.
    var people: any PeopleDirectory
    /// Where the app keeps the descriptions of attachments' media.
    var media: (any MediaDirectory)?

    /// The timeline of `messages`.
    ///
    /// - Parameters:
    ///   - messages: The messages shown, oldest first.
    ///   - unreadDivider: Where the unread line goes, or nil for none.
    ///   - quoted: Messages replies may quote, by identifier: those shown and those looked up beyond them.
    ///   - pendingQuotes: Messages still being looked up, whose replies show no quote yet.
    func items(
        for messages: [Message],
        unreadDivider: UnreadDivider?,
        quoted: [Message.ID: Message],
        pendingQuotes: Set<Message.ID>
    ) -> [TimelineItem] {
        var items: [TimelineItem] = []
        items.reserveCapacity(messages.count + 8)
        for (index, message) in messages.enumerated() {
            let previous = index > messages.startIndex ? messages[index - 1] : nil
            let next = index + 1 < messages.endIndex ? messages[index + 1] : nil
            let startsDay = previous.map { !calendar.isDate($0.sentDate, inSameDayAs: message.sentDate) } ?? true
            if startsDay {
                items.append(.day(calendar.startOfDay(for: message.sentDate)))
            }
            let isFirstUnread = unreadDivider?.firstUnread == message.id
            if let unreadDivider, isFirstUnread {
                items.append(.unreadDivider(count: unreadDivider.count))
            }
            let continuesPrevious = !isFirstUnread
                && previous.map { runPolicy.continues($0, with: message, in: calendar) } == true
            let continuesNext = next.map { next in
                unreadDivider?.firstUnread != next.id && runPolicy.continues(message, with: next, in: calendar)
            } == true
            items.append(.message(MessageItem(
                message,
                run: RunPosition(continuesPrevious: continuesPrevious, continuesNext: continuesNext),
                showsAuthor: isGroup && message.direction == .incoming && !continuesPrevious,
                quote: quote(for: message, quoted: quoted, pending: pendingQuotes),
                people: people,
                media: media
            )))
        }
        return items
    }

    /// The quote above `message`: nil for no reply, or while its original is looked up; unavailable when the
    /// original isn't on this device, or is in another conversation, which a reply can't quote.
    func quote(for message: Message, quoted: [Message.ID: Message], pending: Set<Message.ID>) -> QuoteSummary? {
        guard let id = message.inReplyTo, !pending.contains(id) else { return nil }
        guard let original = quoted[id], original.conversationID == message.conversationID else {
            return .unavailable
        }
        return QuoteSummary(original, author: people.summary(of: original.author), media: media)
    }
}
