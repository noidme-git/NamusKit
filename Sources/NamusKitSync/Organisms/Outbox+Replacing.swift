import Foundation
import NamusKitCore

// Taking out the items that later versions replace: those with one replacement key for one destination.
extension Outbox {
    /// The items that are versions of one thing: those for one destination with one replacement key.
    private struct Versions: Hashable {
        let destination: String
        let replacementKey: String
    }

    /// Takes out the items that later versions replace, as ``cancel(_:to:)`` does: among the items for one
    /// destination with one replacement key, each that no transport has accepted and whose send isn't under way,
    /// besides the one added last.
    ///
    /// Items are added in the order of their sequences once the saved ones are loaded, so the outbox calls this only
    /// from then on: when an item is added, when a send ends without a transport accepting its item, and once the
    /// saved items are in. Each time, it runs before the outbox makes room, so a replaced item never pushes out the
    /// version that replaces it.
    ///
    /// - Parameter destination: The destination whose items to look at, or nil, the default, for every destination.
    func takeOutReplacedItems(to destination: String? = nil) {
        var versions: [Versions: [Entry]] = [:]
        for entry in entries.values where destination.map({ $0 == entry.item.destination }) ?? true {
            guard let replacementKey = entry.item.replacementKey else { continue }
            versions[Versions(destination: entry.item.destination, replacementKey: replacementKey), default: []]
                .append(entry)
        }
        var replaced: [Key] = []
        for group in versions.values where group.count > 1 {
            guard let latest = group.max(by: { $0.sequence < $1.sequence }) else { continue }
            replaced += group
                .filter { $0.key != latest.key && $0.state != .accepted && $0.sendID == nil }
                .map(\.key)
        }
        guard !replaced.isEmpty else { return }
        for key in replaced {
            forget(key)
        }
        log.info("Replaced \(replaced.count) items not yet accepted with a newer version")
    }

    /// Takes out `entry`'s item, whose send just ended without a transport accepting it, when a later version was
    /// added while it was being sent.
    ///
    /// - Parameter entry: The item's entry as the send left it, with no send under way.
    /// - Returns: Whether the item was taken out.
    func takeOutIfReplaced(_ entry: Entry) -> Bool {
        guard entry.item.replacementKey != nil else { return false }
        entries[entry.key] = entry
        takeOutReplacedItems(to: entry.item.destination)
        return entries[entry.key] == nil
    }
}
