import Foundation

/// Changes to messages beyond those shown that arrive while older history is being read: a page or a quoted message
/// read then may be a copy from before them, so they're laid over what the read brings before it shows.
///
/// The latest change to a message wins: a save after a removal brings it back, and a removal after a save takes it out.
struct HeldChanges {
    /// The latest copy saved of each message, by key.
    private var saved: [MessageRecord.Key: MessageRecord] = [:]
    /// The messages removed.
    private var removed: Set<MessageRecord.Key> = []

    /// How many messages the changes are about.
    var count: Int {
        saved.count + removed.count
    }

    /// Holds a message saved.
    mutating func save(_ message: MessageRecord) {
        saved[message.key] = message
        removed.remove(message.key)
    }

    /// Holds the removal of the messages with `keys`.
    mutating func remove(_ keys: some Sequence<MessageRecord.Key>) {
        for key in keys {
            saved[key] = nil
            removed.insert(key)
        }
    }

    /// Lays the changes over one message read: nil when it was removed, its latest copy when it was saved again, and
    /// the message as read otherwise.
    func applied(to message: MessageRecord) -> MessageRecord? {
        guard !removed.contains(message.key) else { return nil }
        return saved[message.key] ?? message
    }

    /// The latest copy of the message with `key` saved while it was being read, or nil: what a quote shows when the
    /// read found an older copy.
    func latest(_ key: MessageRecord.Key) -> MessageRecord? {
        saved[key]
    }

    /// The first in history of the messages with identifier `id` saved while they were being read, or nil: what a
    /// quote shows when the read found none, because the message arrived after it.
    func first(withID id: MessageRecord.ID) -> MessageRecord? {
        saved.values.filter { $0.key.id == id }.min { $0.comesBefore($1) }
    }

    /// Whether the message with `key` was removed while it was being read.
    func isRemoved(_ key: MessageRecord.Key) -> Bool {
        removed.contains(key)
    }

    /// A page read from history, oldest first, with the changes laid over it: removed messages out, saved ones at
    /// their latest, and messages saved since the read that fall within the page's history dates added in their place.
    ///
    /// - Parameters:
    ///   - page: The messages read, oldest first.
    ///   - shown: The messages shown already, which the page and what's added leave out.
    ///   - reachesStart: Whether the page reaches the conversation's first message, so every message older than
    ///     those shown belongs in it.
    func applied(
        to page: [MessageRecord],
        excluding shown: Set<MessageRecord.Key>,
        reachesStart: Bool
    ) -> [MessageRecord] {
        var messages = page.filter { !shown.contains($0.key) }.compactMap { applied(to: $0) }
        let present = Set(page.map(\.key)).union(shown)
        let oldest = page.first?.historyDate
        let arrivals = saved.values
            .filter { message in
                guard !present.contains(message.key) else { return false }
                guard !reachesStart else { return true }
                return oldest.map { message.historyDate >= $0 } ?? false
            }
            .sorted { $0.comesBefore($1) }
        for message in arrivals {
            let index = messages.lastIndex { $0.historyDate <= message.historyDate }.map { $0 + 1 }
                ?? messages.startIndex
            messages.insert(message, at: index)
        }
        return messages
    }
}
