import Foundation

extension BlockList.Snapshot {
    /// This list and `other` as one: every item either blocks, unless it was unblocked on either after it was last
    /// blocked, with the removals made since `cutoff`, and the later of the two dates.
    ///
    /// Each item is judged by its own dates, not the lists': a list restored from an older copy, or changed since for
    /// other reasons, never brings back what was unblocked after the copy blocked it. A block and an unblock at the
    /// same moment leave the item blocked. A removal older than `cutoff` still unblocks the older block this merge
    /// brings, and is then dropped. Merging is the same either way round.
    ///
    /// The package's stores that sync build what they send with it, so they merge as the list does.
    package func merging(_ other: Self, keepingRemovalsSince cutoff: Date) -> Self {
        let blocked = items.merging(other.items, uniquingKeysWith: max)
        let unblocked = removals.merging(other.removals, uniquingKeysWith: max)
        return Self(
            items: blocked.filter { item, blockedDate in
                unblocked[item].map { $0 <= blockedDate } ?? true
            },
            removals: unblocked.filter { item, unblockedDate in
                unblockedDate >= cutoff && (blocked[item].map { $0 < unblockedDate } ?? true)
            },
            updatedDate: max(updatedDate, other.updatedDate)
        )
    }
}
