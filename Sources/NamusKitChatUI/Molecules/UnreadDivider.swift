import NamusKitMessaging

/// Where a conversation's unread line goes as it opens: above the first message from someone else the person hasn't
/// read, with how many came.
///
/// It's worked out once, when the conversation opens, and stays put while it's open, so reading doesn't move it; it
/// goes when the person sends a message.
struct UnreadDivider: Sendable, Hashable {
    /// The message the line goes above.
    var firstUnread: Message.ID
    /// How many messages came since the person last read the conversation.
    var count: Int

    /// The line for `messages`, oldest first, or nil when none is unread.
    ///
    /// The line goes above the oldest unread message from someone else that isn't deleted. Its count is the store's
    /// `unreadCount`, which counts messages beyond the page too, or the page's own count when that's higher, as when a
    /// message arrived between the two reads.
    ///
    /// - Parameters:
    ///   - messages: The messages shown, oldest first.
    ///   - unreadCount: How many messages the store counts unread in the conversation.
    init?(in messages: [Message], unreadCount: Int) {
        let isUnread = { (message: Message) in
            message.direction == .incoming && !message.isRead && !message.isDeleted
        }
        guard let first = messages.firstIndex(where: isUnread) else { return nil }
        firstUnread = messages[first].id
        count = max(unreadCount, messages[first...].count(where: isUnread))
    }
}
