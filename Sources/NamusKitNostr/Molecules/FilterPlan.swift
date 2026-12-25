import Foundation

/// Filters fitted to what one relay takes: each filter split into filters within the relay's values per filter, the
/// filters grouped into requests within its filters per request, and each filter's `limit` kept to the relay's.
///
/// A filter with long lists, such as 64 cells or 300 authors, is split one list at a time, the longest first: every
/// part keeps the filter's other lists and conditions, and takes some of the split list's values, so the parts
/// together match exactly the events the filter matches. A filter whose lists hold one value each, but more of them
/// than the relay takes, can't be split smaller and goes whole.
///
/// ```swift
/// let plan = FilterPlan([Filter(kinds: [.classifiedListing], tags: ["g": cells])], limits: information.limits)
/// for request in plan.requests {
///     let subscription = try await relay.subscribe(to: request)
///     …
/// }
/// ```
///
/// Each part keeps its filter's `limit`, kept to ``RelayLimits/maxLimit``, and a relay applies it to each part, so the
/// requests together can return more events than one filter would: keep the newest of them.
public struct FilterPlan: Sendable, Equatable {
    /// The filters, each list of which fits one request to the relay, in the order of the filters they come from.
    public let requests: [[Filter]]

    /// Plans `filters` for a relay that takes `limits`.
    ///
    /// - Parameters:
    ///   - filters: The filters to send.
    ///   - limits: What the relay takes, as its information publishes it; ``RelayLimits/conservative`` by default,
    ///     for a relay that publishes nothing.
    public init(_ filters: [Filter], limits: RelayLimits = .conservative) {
        let room = max(1, limits.maxValuesPerFilter)
        let parts = filters.flatMap { filter in
            var kept = filter
            kept.limit = filter.limit.map { min($0, max(0, limits.maxLimit)) }
            return Self.parts(of: kept, within: room)
        }
        let size = max(1, limits.maxFiltersPerRequest)
        requests = stride(from: 0, to: parts.count, by: size).map { start in
            Array(parts[start ..< min(start + size, parts.count)])
        }
    }

    /// `filter` split into filters of at most `room` values each, its longest list first; or `filter` itself when
    /// it fits, or when its longest list holds one value and can't be split.
    private static func parts(of filter: Filter, within room: Int) -> [Filter] {
        let lists = ValueList.lists(of: filter)
        let total = lists.reduce(0) { $0 + $1.count }
        let first = lists.reduce(nil as ValueList?) { longest, list in
            list.count > (longest?.count ?? 0) ? list : longest
        }
        guard total > room, let longest = first, longest.count > 1 else {
            return [filter]
        }
        // The other lists stay whole in every part, so the longest takes the room they leave; when they fill it on
        // their own, the longest is halved and each half is split again, the next longest in its turn.
        let left = room - (total - longest.count)
        let size = left > 0 ? left : (longest.count + 1) / 2
        return longest.parts(of: filter, size: size).flatMap { parts(of: $0, within: room) }
    }
}

/// One of a filter's lists of values, which a plan splits, with how many values it holds.
private struct ValueList {
    /// Which list it is.
    enum Field {
        case ids, authors, kinds, tag(Filter.TagName)
    }

    let field: Field
    let count: Int

    /// The lists of `filter` that hold values, in a fixed order: IDs, authors, kinds, then tags by letter. Of two lists
    /// of one length, the first in this order is split first.
    static func lists(of filter: Filter) -> [ValueList] {
        var lists: [ValueList] = []
        if let ids = filter.ids { lists.append(ValueList(field: .ids, count: ids.count)) }
        if let authors = filter.authors { lists.append(ValueList(field: .authors, count: authors.count)) }
        if let kinds = filter.kinds { lists.append(ValueList(field: .kinds, count: kinds.count)) }
        for name in filter.tags.keys.sorted(by: { $0.letter < $1.letter }) {
            lists.append(ValueList(field: .tag(name), count: filter.tags[name]?.count ?? 0))
        }
        return lists
    }

    /// `filter` once for each run of `size` of this list's values, in their sorted order, the run in place of the list.
    func parts(of filter: Filter, size: Int) -> [Filter] {
        switch field {
        case .ids:
            Self.runs(of: filter.ids ?? [], size: size, by: { $0.hexEncodedString() }).map { run in
                var part = filter
                part.ids = run
                return part
            }
        case .authors:
            Self.runs(of: filter.authors ?? [], size: size, by: { $0.hexEncodedString() }).map { run in
                var part = filter
                part.authors = run
                return part
            }
        case .kinds:
            Self.runs(of: filter.kinds ?? [], size: size, by: { $0 }).map { run in
                var part = filter
                part.kinds = run
                return part
            }
        case .tag(let name):
            Self.runs(of: filter.tags[name] ?? [], size: size, by: { $0 }).map { run in
                var part = filter
                part.tags[name] = run
                return part
            }
        }
    }

    /// `values` in runs of `size`, sorted by `key` so a plan is the same every time.
    private static func runs<Value, Key: Comparable>(
        of values: Set<Value>,
        size: Int,
        by key: (Value) -> Key
    ) -> [Set<Value>] {
        let sorted = values.sorted { key($0) < key($1) }
        return stride(from: 0, to: sorted.count, by: size).map { start in
            Set(sorted[start ..< min(start + size, sorted.count)])
        }
    }
}
