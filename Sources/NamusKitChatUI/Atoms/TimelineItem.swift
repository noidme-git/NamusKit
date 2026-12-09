import Foundation
import NamusKitMessaging

/// One item in a conversation's timeline, oldest first: a message, the start of a day, or the line above the first
/// message the person hasn't read.
///
/// ```swift
/// ForEach(model.timeline) { item in
///     switch item {
///     case .message(let message): Text(verbatim: message.text)
///     case .day(let day): Text(day, format: .dateTime.day().month())
///     case .unreadDivider(let count): Text("\(count) unread messages")
///     }
/// }
/// ```
public enum TimelineItem: Sendable, Equatable, Identifiable {
    /// A message.
    case message(MessageItem)
    /// The start of a day, in the model's calendar, before that day's first message. The app words it, such as
    /// "Today", "Monday" or "4 December".
    case day(Date)
    /// The line above the first message that came since the person last read the conversation, with how many came,
    /// as when the conversation opened.
    case unreadDivider(count: Int)

    /// What identifies an item in its timeline, stable while the item stays.
    public enum ID: Sendable, Hashable {
        /// A message, by its identifier.
        case message(Message.ID)
        /// A day, by its start.
        case day(Date)
        /// The unread line: a timeline has at most one.
        case unreadDivider
    }

    /// The item's identifier in its timeline.
    public var id: ID {
        switch self {
        case .message(let message): .message(message.id)
        case .day(let start): .day(start)
        case .unreadDivider: .unreadDivider
        }
    }
}
