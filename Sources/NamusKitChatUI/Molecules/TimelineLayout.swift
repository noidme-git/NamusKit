import Foundation
import NamusKitCore
import NamusKitUI

/// Lays a conversation's messages out as its timeline: a day's start before its first message, by history date, the
/// unread line above the first unread one, each message joined to its run, its author named where a group's bubble
/// names them, its quote resolved, and the card of the offer step it carries.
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
    /// Where the offers among the messages stand, for the cards of their makes and counters; none by default.
    var offers = OfferProgress([], at: .distantPast)
    /// The answers the app's rules allow the person on an offer as it stands.
    var offerPolicy: @Sendable (OfferProgress.Negotiation, PersonID) -> [OfferSummary.Step] = {
        $0.responses(for: $1)
    }

    /// The timeline of `messages`.
    ///
    /// - Parameters:
    ///   - messages: The messages shown, oldest first.
    ///   - unreadDivider: Where the unread line goes, or nil for none.
    ///   - quoted: Messages replies may quote, by identifier: those shown and those looked up beyond them.
    ///   - pendingQuotes: Messages still being looked up, whose replies show no quote yet.
    func items(
        for messages: [MessageRecord],
        unreadDivider: UnreadDivider?,
        quoted: [MessageRecord.ID: MessageRecord],
        pendingQuotes: Set<MessageRecord.ID>
    ) -> [TimelineItem] {
        var items: [TimelineItem] = []
        items.reserveCapacity(messages.count + 8)
        for (index, message) in messages.enumerated() {
            let previous = index > messages.startIndex ? messages[index - 1] : nil
            let next = index + 1 < messages.endIndex ? messages[index + 1] : nil
            let startsDay = previous.map { !calendar.isDate($0.historyDate, inSameDayAs: message.historyDate) } ?? true
            if startsDay {
                items.append(.day(calendar.startOfDay(for: message.historyDate)))
            }
            let isFirstUnread = unreadDivider?.firstUnread == message.key
            if let unreadDivider, isFirstUnread {
                items.append(.unreadDivider(count: unreadDivider.count))
            }
            let continuesPrevious = !isFirstUnread
                && previous.map { runPolicy.continues($0, with: message, in: calendar) } == true
            let continuesNext = next.map { next in
                unreadDivider?.firstUnread != next.key && runPolicy.continues(message, with: next, in: calendar)
            } == true
            items.append(.message(item(
                message,
                run: RunPosition(continuesPrevious: continuesPrevious, continuesNext: continuesNext),
                showsAuthor: isGroup && message.direction == .incoming && !continuesPrevious,
                quoted: quoted,
                pending: pendingQuotes
            )))
        }
        return items
    }

    /// The bubble of `message`, quoting the message it replies to: no quote while that's looked up, and an
    /// unavailable one when it isn't on this device, or is in another conversation, which a reply can't quote. A make
    /// or a counter shows its offer's card.
    func item(
        _ message: MessageRecord,
        run: RunPosition,
        showsAuthor: Bool,
        quoted: [MessageRecord.ID: MessageRecord],
        pending: Set<MessageRecord.ID>
    ) -> MessageItem {
        let original = message.inReplyTo.flatMap { quoted[$0] }
        var item = MessageItem(
            message,
            run: run,
            showsAuthor: showsAuthor,
            quoting: original,
            offer: offers.summary(of: message, for: people.you, policy: offerPolicy),
            people: people,
            media: media
        )
        if let id = message.inReplyTo, pending.contains(id) {
            item.quote = nil
        }
        return item
    }
}
