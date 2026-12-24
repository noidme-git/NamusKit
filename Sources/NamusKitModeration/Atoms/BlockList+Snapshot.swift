import Foundation

extension BlockList {
    /// A block list at one moment: what it blocks, and since when, and what was unblocked lately, and when.
    ///
    /// The removals are how two devices' lists merge: an item another device still blocks goes when it was unblocked
    /// here after that device blocked it, so a list restored from another copy never brings back what a person
    /// unblocked. A list keeps them for ``BlockList/Limits/keepRemovals``.
    ///
    /// It's coded as an object of its items and removals, each keyed by the item's coded text, and its date. Its items
    /// are personal data: code that logs writes only their count. Pure value code: it doesn't log.
    public struct Snapshot: Sendable, Hashable, Codable {
        /// What the list blocks, and when each was blocked.
        public var items: [Item: Date]
        /// What was unblocked lately, and when.
        public var removals: [Item: Date]
        /// When the list last changed: `Date.distantPast` for a list that never has.
        public var updatedDate: Date

        /// Creates a snapshot.
        ///
        /// - Parameters:
        ///   - items: What the list blocks, and when each was blocked; nothing by default.
        ///   - removals: What was unblocked lately, and when; nothing by default.
        ///   - updatedDate: When the list last changed.
        public init(items: [Item: Date] = [:], removals: [Item: Date] = [:], updatedDate: Date) {
            self.items = items
            self.removals = removals
            self.updatedDate = updatedDate
        }

        /// A list that blocks nothing and has never changed.
        static let empty = Snapshot(updatedDate: .distantPast)

        /// Whether the list blocks `item`.
        func contains(_ item: Item) -> Bool {
            items[item] != nil
        }
    }
}
