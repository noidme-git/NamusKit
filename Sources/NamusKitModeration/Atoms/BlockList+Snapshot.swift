import Foundation

extension BlockList {
    /// A block list at one moment: what it blocks, and since when, and what was unblocked lately, and when.
    ///
    /// The removals are how two devices' lists merge: an item another device still blocks goes when it was unblocked
    /// here after that device blocked it, so a list restored from another copy never brings back what a person
    /// unblocked. A list keeps them for ``BlockList/Limits/keepRemovals``.
    ///
    /// It's coded as an object of its items and removals, each keyed by the item's coded text, and its date. Reading
    /// one leaves out only an item or removal whose key this version doesn't read as an item, such as an identifier it
    /// refuses or a kind it doesn't know, so one such entry never costs the rest of the list. Its items are personal
    /// data: code that logs writes only their count. Pure value code: it doesn't log.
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

        /// Reads a snapshot, leaving out each item and removal whose key isn't an item this version reads.
        ///
        /// - Throws: `DecodingError` when it isn't an object of items and removals, each a date by its key, and a date.
        public init(from decoder: any Decoder) throws {
            self = try Decoded(from: decoder).snapshot
        }

        /// A list that blocks nothing and has never changed.
        static let empty = Snapshot(updatedDate: .distantPast)

        /// Whether the list blocks `item`.
        func contains(_ item: Item) -> Bool {
            items[item] != nil
        }
    }
}

extension BlockList.Snapshot {
    /// A snapshot as it's read, and how many of its entries were left out, for the store that reads it to log.
    struct Decoded: Decodable {
        /// The snapshot, without the entries left out.
        let snapshot: BlockList.Snapshot
        /// How many items and removals were left out, as their keys aren't items this version reads.
        let leftOutCount: Int

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: SnapshotKey.self)
            var leftOutCount = 0
            func entries(_ key: SnapshotKey) throws -> [BlockList.Item: Date] {
                var entries: [BlockList.Item: Date] = [:]
                for (text, date) in try container.decode([String: Date].self, forKey: key) {
                    if let item = BlockList.Item(text: text) {
                        entries[item] = date
                    } else {
                        leftOutCount += 1
                    }
                }
                return entries
            }
            snapshot = BlockList.Snapshot(
                items: try entries(.items),
                removals: try entries(.removals),
                updatedDate: try container.decode(Date.self, forKey: .updatedDate)
            )
            self.leftOutCount = leftOutCount
        }
    }
}

/// The keys of a snapshot's coded object, as the snapshot's synthesized encoding writes them.
private enum SnapshotKey: String, CodingKey {
    case items, removals, updatedDate
}
