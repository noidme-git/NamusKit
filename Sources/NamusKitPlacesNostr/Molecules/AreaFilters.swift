import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces

extension AreaEventMapping {
    /// The filters that read the feed's posts in `cover` that match `query`, split so that none holds more values than
    /// the relay takes in one filter.
    ///
    /// One filter asks for the feed's kinds, the cover's cells as `#g` (none for ``AreaCover/everywhere``), the keys of
    /// the query's people as authors, through the mapping's `PersonKeys` (anyone when it names none), the query's
    /// topics as `#t` and labels as `#l` (none when it has none), the labels with the mapping's namespace as `#L`, so
    /// the same label under another namespace isn't asked for (NIP-32), and its earliest date as `since`. When that's
    /// more values than `maximumValuesPerFilter`, the longest list is cut, a value at a time, until they fit, the cells
    /// first when two are as long, and the filters ask for every combination of the lists' parts, each once: together
    /// they match what the one filter would. The first filters hold the cells nearest the cover's centre, which the
    /// cover lists first.
    ///
    /// The mapping has no limit of its own: pass the relay's, such as the `max_filter_values` its information
    /// document publishes, or a conservative one when it publishes none. The list may be longer than the relay's
    /// `max_filters`, the most filters it takes in one request: send it over as many requests as that needs.
    ///
    /// ```swift
    /// let filters = try mapping.filters(in: cover, matching: query, maximumValuesPerFilter: 50, limit: 100)
    /// ```
    ///
    /// - Parameters:
    ///   - cover: The cells to read.
    ///   - query: What the posts must match.
    ///   - maximumValuesPerFilter: The most values the relay takes in one filter, across its kinds, authors and tags.
    ///   - until: The latest date a post may have, such as where a page ended; none by default.
    ///   - limit: How many stored posts each filter asks for at most; the relay's own limit by default.
    /// - Returns: The filters, or none when the query asks for no one, or the feed reads no kinds.
    /// - Throws: ``AreaPostError/invalid(field:)`` naming `authors` when the query names a person the mapping's
    ///   `PersonKeys` knows no key for, and ``AreaPostError/unsupported`` when even one value of each list is more
    ///   than the relay takes.
    public func filters(
        in cover: AreaCover,
        matching query: AreaPostQuery,
        maximumValuesPerFilter: Int,
        until: Date? = nil,
        limit: Int? = nil
    ) throws(AreaPostError) -> [Filter] {
        let cells = cover.cells.map(\.rawValue)
        let topics = query.topics.sorted()
        let labels = query.labels.sorted()
        let namespaces = labels.isEmpty ? [] : [labelNamespace]
        let kinds = codec.kinds.sorted()
        guard !kinds.isEmpty else { return [] }
        var authors: [PublicKey] = []
        if let people = query.authors {
            guard !people.isEmpty else { return [] }
            authors = try keys(of: people)
        }

        var lengths: [FilterList: Int] = [.kinds: kinds.count]
        lengths[.cells] = cells.isEmpty ? nil : cells.count
        lengths[.authors] = authors.isEmpty ? nil : authors.count
        lengths[.topics] = topics.isEmpty ? nil : topics.count
        lengths[.labels] = labels.isEmpty ? nil : labels.count
        lengths[.labelNamespace] = namespaces.isEmpty ? nil : namespaces.count
        guard let sizes = FilterList.sizes(lengths, maximum: maximumValuesPerFilter) else { throw .unsupported }

        var filters = [Filter(since: query.since, until: until, limit: limit)]
        filters = FilterList.split(filters, cells, by: sizes[.cells]) { $0.tags[AreaTags.cell] = Set($1) }
        filters = FilterList.split(filters, authors, by: sizes[.authors]) { $0.authors = Set($1) }
        filters = FilterList.split(filters, topics, by: sizes[.topics]) { $0.tags[AreaTags.topic] = Set($1) }
        filters = FilterList.split(filters, labels, by: sizes[.labels]) { $0.tags[AreaTags.label] = Set($1) }
        filters = FilterList.split(filters, namespaces, by: sizes[.labelNamespace]) {
            $0.tags[AreaTags.labelNamespace] = Set($1)
        }
        filters = FilterList.split(filters, kinds, by: sizes[.kinds]) { $0.kinds = Set($1) }
        return filters
    }

    /// The keys `people` sign with, through the mapping's `PersonKeys`, each once and in the order of their hex.
    private func keys(of people: Set<PersonID>) throws(AreaPostError) -> [PublicKey] {
        var keys: Set<PublicKey> = []
        for person in people {
            guard let key = self.people.key(for: person) else { throw .invalid(field: "authors") }
            keys.insert(key)
        }
        return keys.sorted { $0.hexEncodedString() < $1.hexEncodedString() }
    }
}

/// One of the lists an area's filter holds, in the order the longest of them is cut first when two are as long.
enum FilterList: CaseIterable {
    /// The cover's cells, `#g`.
    case cells
    /// The keys of the query's people, the authors.
    case authors
    /// The query's topics, `#t`.
    case topics
    /// The query's labels, `#l`.
    case labels
    /// The labels' namespace, `#L`: one value, asked for with the labels.
    case labelNamespace
    /// The feed's kinds.
    case kinds

    /// The most values each list takes in one filter, so that all of them together hold at most `maximum`: each whole
    /// when they fit, and otherwise the longest cut a value at a time, so the lists are cut as evenly as they can be.
    /// Nil when even one value of each is more than `maximum`.
    static func sizes(_ lengths: [FilterList: Int], maximum: Int) -> [FilterList: Int]? {
        var sizes = allCases.compactMap { list in lengths[list].map { (list: list, size: $0) } }
        guard sizes.count <= maximum else { return nil }
        // `max(by:)` keeps the first of equal elements, so a tie cuts the list that comes first.
        while sizes.reduce(0, { $0 + $1.size }) > maximum,
              let longest = sizes.indices.max(by: { sizes[$0].size < sizes[$1].size }) {
            sizes[longest].size -= 1
        }
        return Dictionary(uniqueKeysWithValues: sizes.map { ($0.list, $0.size) })
    }

    /// Each of `filters` once for each part of `values` cut into `size`, with `set` giving it that part, the filters
    /// in order and each one's parts in order; `filters` as they are when the list isn't asked for.
    static func split<Value>(
        _ filters: [Filter],
        _ values: [Value],
        by size: Int?,
        setting set: (inout Filter, ArraySlice<Value>) -> Void
    ) -> [Filter] {
        guard let size else { return filters }
        let parts = stride(from: 0, to: values.count, by: size).map { values[$0..<min($0 + size, values.count)] }
        return filters.flatMap { filter in
            parts.map { part in
                var filter = filter
                set(&filter, part)
                return filter
            }
        }
    }
}
