import Foundation
import NamusKitNostr

/// Where the next page of a read in pages starts: the second the last page's oldest event was made, and the events of
/// that second the pages gave already, so a second two pages share loses none of its events.
///
/// Relays send stored events newest first, and a filter's `until` takes in its whole second, so the next page asks up
/// to that second again, with its limit raised by the events of it already read. Pure value code: it doesn't log.
struct PageMark: Sendable, Hashable {
    /// The latest second the next page reads, included.
    let until: Date
    /// The events of that second the pages before gave.
    let seen: Set<Event.ID>

    /// The mark after a page of `events` that filled its `limit`: at the second of the oldest of its newest `limit`,
    /// with the events of that second among them and, when it's the same second, those the earlier pages gave; nil for
    /// a page of no events.
    ///
    /// Only the newest `limit` count, as those are the ones the relays sent for the page: an older event that another
    /// filter of the same request also matched never moves the mark past events the page didn't reach.
    static func after(_ events: [Event], limit: Int, continuing previous: PageMark?) -> PageMark? {
        let page = events.sorted { $0.createdAt > $1.createdAt }.prefix(max(1, limit))
        guard let oldest = page.last?.createdAt else { return nil }
        var seen = Set(page.filter { $0.createdAt == oldest }.map(\.id))
        if let previous, previous.until == oldest {
            seen.formUnion(previous.seen)
        }
        return PageMark(until: oldest, seen: seen)
    }
}
