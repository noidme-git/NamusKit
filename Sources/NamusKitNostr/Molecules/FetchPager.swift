import Foundation

/// One relay's answer to one request of a fetch: the filters as they were sent, each with the `limit` it was sent
/// with, the stored events the relay sent for them, expired ones included, and whether the relay's reader drops those.
struct FetchAnswer: Sendable {
    /// The filters of the request, as sent.
    let filters: [Filter]
    /// The stored events the relay sent for them, every one, expired or not.
    let events: [Event]
    /// Whether an event of the answer that has expired (NIP-40) is left out of the page, as the relay's subscriptions
    /// drop one (``Relay/Configuration/dropsExpiredEvents``).
    let dropsExpiredEvents: Bool
}

/// The rules of a paged fetch, which every relay service follows: what to ask the relays for a page, and what page
/// their answers give.
///
/// A page asks each relay for the filters' events dated up to the second the page starts at, `until`, inclusive as
/// relays read it, with a `limit` that covers the events of that second already returned as well as a page of new
/// ones. It drops those already returned, which several events of one second make necessary, and keeps the rest
/// newest first.
///
/// A relay that sends as many events for a filter as the limit it was sent may hold more: what it sent is whole only
/// down to the second of the last of them by the limit, the cut. So a page keeps only events dated at or after the
/// newest cut of every relay and filter, and the next page starts at the second of its last event. The second is cut
/// whole, not at that last event: an answer to the whole limit asked holds a page of events not yet returned, so a
/// page never reads past it anyway; and when a relay's cap lowered the limit, a second whose events just fill that cap
/// keeps no other relay's or filter's events of that second from the page. So pages follow the order relays keep,
/// newest first and of one second the lower ID first, unless a cap lowered a limit: then the events of one second may
/// come across a page edge in another order, each still once. It ends the fetch when no relay sent as many events as
/// a limit and the page holds every event left.
///
/// A cursor remembers at most ``FetchCursor/capacity`` events of one second. When the events of the second a page
/// starts at that it can return are all returned already, or it can remember no more of them, it skips the rest of
/// that second and reads on from the one before, as ``Outcome/skippedSecond`` says.
///
/// It pages by every event the relays sent, so an event that has expired (NIP-40) counts as the relay sent it: a
/// relay may still send one it hasn't deleted yet, and an answer judged without it would look whole. Only once the
/// page is cut does it leave such an event out, when every relay that sent it drops expired events, as their
/// subscriptions would; so a page can hold fewer events than its size, or none, and still read on.
///
/// A fetch with any filter that searches (NIP-50) isn't paged by date: a relay ranks its matches, best first, and
/// applies a filter's `limit` to that ranking, so its answer can't be cut at a second. Such a fetch reads one page, its
/// filters that don't search too, the best matches the relays send, the first of each answer, then the second of each,
/// and so on, and gives no cursor; a cursor given with one is refused.
///
/// It's a value with no side effects: a relay service asks the relays for ``window``, gives their answers to
/// ``read(_:at:)``, and asks again after a skipped second, which happens at most once a page.
struct FetchPager: Sendable {
    /// What a page's answers give.
    enum Outcome: Sendable, Hashable {
        /// The page.
        case page(FetchPage)
        /// The rest of a second was skipped, as a cursor can remember no more of it, or a relay sends no more of it
        /// for one request: ask for ``window`` again.
        case skippedSecond
    }

    /// The filters fetched, as the caller gave them.
    private let filters: [Filter]
    /// Whether a filter searches, so the fetch reads one page, in the relays' ranking.
    private let searches: Bool
    /// The most events a page holds.
    private let pageSize: Int
    /// The digest of `filters`, which the cursors it gives hold.
    private let digest: Data
    /// The second the page reads from, down, inclusive; `nil` for the newest.
    private var until: Int?
    /// The first bytes of the IDs of the events dated `until` already returned.
    private var seen: Set<Data>
    /// Whether this page has skipped the rest of a second already.
    private var hasSkipped = false

    /// A page of `filters` after `cursor`, or the first page.
    ///
    /// - Parameter pageSize: The most events a page holds, from 1 to ``FetchCursor/capacity``; others are taken to the
    ///   nearer of the two.
    /// - Throws: ``NostrError/invalidCursor`` when a fetch of other events gave `cursor`, or `filters` search, which
    ///   reads only one page.
    init(_ filters: [Filter], pageSize: Int, after cursor: FetchCursor?) throws(NostrError) {
        let digest = FetchCursor.digest(of: filters)
        searches = filters.contains { $0.search != nil }
        if let cursor, cursor.filtersDigest != digest || searches {
            throw .invalidCursor
        }
        self.filters = filters
        self.pageSize = min(max(1, pageSize), FetchCursor.capacity)
        self.digest = digest
        until = cursor?.until
        seen = cursor?.seen ?? []
    }

    /// The filters to send every relay: each filter dated up to the page's start, and its `limit` the events of that
    /// second already returned and a page more, within what a cursor remembers. A filter's own `limit` gives way.
    var window: [Filter] {
        let wanted = min(pageSize + seen.count, FetchCursor.capacity)
        return filters.map { filter in
            var asked = filter
            if let until {
                let own = filter.until.map(UnsignedEvent.timestamp(of:)) ?? until
                asked.until = Date(timeIntervalSince1970: TimeInterval(min(until, own)))
            }
            asked.limit = wanted
            return asked
        }
    }

    /// The page the relays' `answers` to ``window`` give, without the events that have expired by `now` and only
    /// relays that drop expired events sent; or that the rest of a second was skipped. `answers` come in the order of
    /// the relays, which a search's page ranks them in.
    mutating func read(_ answers: [FetchAnswer], at now: Date) -> Outcome {
        let keptExpired = Set(answers.filter { !$0.dropsExpiredEvents }.flatMap(\.events).map(\.id))
        func shown(_ events: [Event]) -> [Event] {
            events.filter { !$0.isExpired(at: now) || keptExpired.contains($0.id) }
        }
        if searches {
            return .page(FetchPage(events: Array(shown(Self.ranked(answers)).prefix(pageSize)), next: nil))
        }
        var events: [Event.ID: Event] = [:]
        var cut: Int?
        for answer in answers {
            var sent: [Event.ID: Event] = [:]
            for event in answer.events where answer.filters.contains(where: { $0.matches(event) }) {
                sent[event.id] = event
            }
            events.merge(sent) { kept, _ in kept }
            for filter in answer.filters {
                guard let limit = filter.limit, limit > 0 else { continue }
                let matching = sent.values.filter(filter.matches)
                guard matching.count >= limit else { continue }
                let second = matching.sorted(by: Event.comesFirst)[limit - 1].timestamp
                cut = max(cut ?? second, second)
            }
        }
        let left = events.values
            .filter { event in event.timestamp >= (cut ?? .min) && !isSeen(event) }
            .sorted(by: Event.comesFirst)
        var taken = Array(left.prefix(pageSize))
        if let last = taken.last, last.timestamp == until {
            taken = Array(taken.prefix(max(0, FetchCursor.capacity - seen.count)))
        }
        guard let last = taken.last else {
            return cut == nil && left.isEmpty ? .page(FetchPage(events: [], next: nil)) : skipSecond(cut)
        }
        if cut == nil, taken.count == left.count {
            return .page(FetchPage(events: shown(taken), next: nil))
        }
        var returned = Set(taken.filter { $0.timestamp == last.timestamp }.map(FetchCursor.prefix(of:)))
        if last.timestamp == until {
            returned.formUnion(seen)
        }
        let next = FetchCursor(filtersDigest: digest, until: last.timestamp, seen: returned)
        return .page(FetchPage(events: shown(taken), next: next))
    }

    /// The events of `answers` as the relays ranked them: the first that matches the rest of its answer's filters of
    /// each answer, then the second of each, and so on, each event once, at its best place.
    private static func ranked(_ answers: [FetchAnswer]) -> [Event] {
        let lists = answers.map { answer in
            answer.events.filter { event in answer.filters.contains { $0.matches(event) } }
        }
        var placed = Set<Event.ID>()
        var ranked: [Event] = []
        for place in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where place < list.count {
                if placed.insert(list[place].id).inserted {
                    ranked.append(list[place])
                }
            }
        }
        return ranked
    }

    /// Whether `event` was returned already: it's dated the second the page starts at, and that second's returned
    /// events include it.
    private func isSeen(_ event: Event) -> Bool {
        event.timestamp == until && seen.contains(FetchCursor.prefix(of: event))
    }

    /// Skips the rest of the second the page starts at, or of the newest cut when it starts at the newest, to read on
    /// from the second before; a second skip in one page gives an empty page that reads on from there instead.
    private mutating func skipSecond(_ cut: Int?) -> Outcome {
        let second = until ?? cut ?? 0
        guard second > 0 else {
            return .page(FetchPage(events: [], next: nil))
        }
        guard !hasSkipped else {
            return .page(FetchPage(events: [], next: FetchCursor(filtersDigest: digest, until: second - 1, seen: [])))
        }
        hasSkipped = true
        until = second - 1
        seen = []
        return .skippedSecond
    }
}
