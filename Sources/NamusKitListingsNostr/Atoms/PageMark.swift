import Foundation
import NamusKitNostr

/// Where the next page of a read starts: the second of the last page's oldest event, and the events of that second the
/// page gave already, so a second two pages share loses none of its events and repeats none.
///
/// Its text is the seconds, then a colon and the events' IDs in hex, separated by commas: `1800000000:ab…,cd…`.
struct PageMark: Hashable {
    /// The latest second the next page reads, included.
    let until: Int
    /// The events of that second the earlier pages gave.
    let seen: Set<Event.ID>

    init(until: Int, seen: Set<Event.ID>) {
        self.until = until
        self.seen = seen
    }

    /// The mark whose text is `text`; nil for text the service didn't make.
    init?(text: String) {
        let parts = text.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first, (1...15).contains(first.utf8.count),
              first.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }),
              let seconds = Int(first) else { return nil }
        var seen: Set<Event.ID> = []
        if parts.count == 2 {
            for hex in parts[1].split(separator: ",", omittingEmptySubsequences: false) {
                guard let id = try? Event.ID(hexEncoded: hex) else { return nil }
                seen.insert(id)
            }
        }
        self.init(until: seconds, seen: seen)
    }

    /// The mark as text, for ``NamusKitListings/ListingResults/nextPage``.
    var text: String {
        seen.isEmpty ? String(until) : "\(until):" + seen.map { $0.hexEncodedString() }.sorted().joined(separator: ",")
    }

    /// The mark after a page of `events`, newest first, that filled its limit: at its oldest second, with the events
    /// of that second this page and, when it's the same second, the earlier ones gave; nil for a page with no events.
    static func after(_ events: [Event], continuing previous: PageMark?) -> PageMark? {
        guard let oldest = events.map(\.createdAt).min() else { return nil }
        let until = Int(oldest.timeIntervalSince1970)
        var seen = Set(events.filter { Int($0.createdAt.timeIntervalSince1970) == until }.map(\.id))
        if let previous, previous.until == until {
            seen.formUnion(previous.seen)
        }
        return PageMark(until: until, seen: seen)
    }
}
