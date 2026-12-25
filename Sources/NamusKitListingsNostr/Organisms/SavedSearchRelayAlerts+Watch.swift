import CryptoKit
import Foundation
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces

// What the matcher watches for a saved search.
extension SavedSearchRelayAlerts {
    /// What the matcher watches for `search`: its area's cells, the topic and labels a search for it is narrowed by,
    /// and the least time between two alerts; nil when its alerts are off, or it searches everywhere, which no matcher
    /// watches.
    func watch(of search: SavedSearch) -> Watch? {
        guard let quietPeriod = policy.schedule.interval(for: search.alerts) else { return nil }
        let cover: AreaCover
        switch search.query.area {
        case .around(let center, let radius):
            cover = AreaCover(
                Region(center: center, radius: radius),
                budget: policy.cellBudget,
                snappingTo: policy.snappingLength
            )
        case .region(let code):
            cover = regions(code) ?? .everywhere
        case nil:
            cover = .everywhere
        }
        guard !cover.isEverywhere else { return nil }
        return Watch(cover: cover, query: indexing.narrowing(of: search.query), quietPeriod: quietPeriod)
    }

    /// What a matcher watches for a saved search, but for the push pass, which the app gives as each watch is sent.
    struct Watch: Sendable, Hashable {
        /// The cells a listing must be filed in one of.
        let cover: AreaCover
        /// The topics and labels a listing must have one of.
        let query: AreaPostQuery
        /// The least time between two alerts.
        let quietPeriod: Duration

        /// The SHA-256 of what the watch asks a matcher for, with the listings' `kind`: its cells in order, the kind,
        /// its labels and topics in order, and its quiet period, each part with its length before it, so no two
        /// watches that ask for different things share one.
        func digest(kind: Event.Kind) -> Data {
            var hash = SHA256()
            for part in [
                cover.cells.map(\.rawValue),
                ["\(kind.rawValue)"],
                query.labels.sorted(),
                query.topics.sorted(),
                ["\(quietPeriod.components.seconds)", "\(quietPeriod.components.attoseconds)"]
            ] {
                hash.update(counted: "\(part.count)")
                for text in part {
                    hash.update(counted: text)
                }
            }
            return Data(hash.finalize())
        }
    }
}

extension SHA256 {
    /// Adds `text` with its length in bytes before it, so no two lists of texts hash alike.
    fileprivate mutating func update(counted text: String) {
        let bytes = Data(text.utf8)
        withUnsafeBytes(of: UInt32(bytes.count).bigEndian) { update(bufferPointer: $0) }
        update(data: bytes)
    }
}
