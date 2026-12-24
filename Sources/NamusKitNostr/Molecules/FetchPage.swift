/// One page of a paged fetch: stored events newest first, and the cursor that reads on from where they stop.
///
/// Its events come once across every page of one fetch, however many share a second or however many relays hold
/// them. It holds at most the page size asked for: fewer on the last page, and on others when a relay sends fewer
/// events for one request than a page holds, the rest of a crowded second is skipped, or events that had expired
/// (NIP-40) are left out, which can leave a page with none. So only a ``next`` of `nil` means the fetch has read to
/// the end, unless it searches.
///
/// It holds the events of the relays that answered its request. A relay that closed the request or went away is left
/// out, and one whose end of stored events timed out is taken as having sent all it holds, so a page can't yet say
/// whether every relay answered: it can lack events only such a relay holds, and its ``next`` can move past them.
///
/// A fetch with any filter that searches (NIP-50) gives one page, its events as the relays rank them, and no
/// ``next``: its filters that don't search are read only to that page too, so fetch a search apart from them.
public struct FetchPage: Sendable, Hashable {
    /// The events, newest first, and of one second the lower ID first, as relays send stored events (NIP-01); for a
    /// search, as the relays rank them, best first.
    public var events: [Event]

    /// Where the next page starts, to pass to the next fetch with the same filters; `nil` when there are no more, and
    /// for a fetch that searches, which reads one page.
    public var next: FetchCursor?

    /// Creates a page, as a stand-in for a relay service gives one.
    ///
    /// - Parameters:
    ///   - events: The events, newest first.
    ///   - next: Where the next page starts, or `nil` for the last page.
    public init(events: [Event], next: FetchCursor?) {
        self.events = events
        self.next = next
    }
}
