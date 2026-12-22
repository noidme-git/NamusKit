import Foundation

/// Changes to messages beyond those shown that arrive while older history is being read: a page or a quoted message
/// read then may be a copy from before them, so they're laid over what the read brings before it shows.
///
/// The latest change to a message wins: a save after a removal brings it back, and a removal after a save takes it out.
struct HeldChanges {
    /// The latest copy saved of each message, by identifier.
    private var saved: [MessageRecord.ID: MessageRecord] = [:]
    /// The messages removed.
    private var removed: Set<MessageRecord.ID> = []

    /// How many messages the changes are about.
    var count: Int {
        saved.count + removed.count
    }

    /// Holds a message saved.
    mutating func save(_ message: MessageRecord) {
        saved[message.key.id] = message
        removed.remove(message.key.id)
    }

    /// Holds the removal of the messages with `keys`.
    mutating func remove(_ keys: some Sequence<MessageRecord.Key>) {
        for key in keys {
            saved[key.id] = nil
            removed.insert(key.id)
        }
    }

    /// Lays the changes over one message read: nil when it was removed, its latest copy when it was saved again by
    /// the same author, and the message as read otherwise.
    func applied(to message: MessageRecord) -> MessageRecord? {
        guard !removed.contains(message.key.id) else { return nil }
        guard let latest = saved[message.key.id], latest.key == message.key else { return message }
        return latest
    }

    /// The latest copy of the message with `id` saved while it was being read, or nil: what a quote shows when the
    /// read found an older copy, or found none because the message arrived after it.
    func latest(_ id: MessageRecord.ID) -> MessageRecord? {
        saved[id]
    }

    /// Whether the message with `id` was removed while it was being read.
    func isRemoved(_ id: MessageRecord.ID) -> Bool {
        removed.contains(id)
    }

    /// A page read from history, oldest first, with the changes laid over it: removed messages out, saved ones at
    /// their latest, and messages saved since the read that fall within the page's dates added in their place.
    ///
    /// - Parameters:
    ///   - page: The messages read, oldest first.
    ///   - shown: The messages shown already, which the page and what's added leave out.
    ///   - reachesStart: Whether the page reaches the conversation's first message, so every message older than
    ///     those shown belongs in it.
    func applied(
        to page: [MessageRecord],
        excluding shown: Set<MessageRecord.ID>,
        reachesStart: Bool
    ) -> [MessageRecord] {
        var messages = page.filter { !shown.contains($0.key.id) }.compactMap { applied(to: $0) }
        let present = Set(page.map(\.key.id)).union(shown)
        let oldest = page.first?.sentDate
        let arrivals = saved.values
            .filter { message in
                guard !present.contains(message.key.id) else { return false }
                guard !reachesStart else { return true }
                return oldest.map { message.sentDate >= $0 } ?? false
            }
            .sorted { ($0.sentDate, $0.key.id.rawValue) < ($1.sentDate, $1.key.id.rawValue) }
        for message in arrivals {
            let index = messages.lastIndex { $0.sentDate <= message.sentDate }.map { $0 + 1 } ?? messages.startIndex
            messages.insert(message, at: index)
        }
        return messages
    }
}
