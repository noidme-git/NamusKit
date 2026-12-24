import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import Testing

/// The filters that read an area for a query: the cover's cells as `#g`, the topics as `#t`, the labels as `#l` and the
/// feed's kinds, split so that no filter holds more values than the relay publishes, and none of their own maximum.
struct AreaFiltersTests {
    let mapping = AreaEventMapping(codec: NoticeCodec())
    let kinds: Set<Event.Kind> = [NoticeCodec.stored, NoticeCodec.ephemeral, NoticeCodec.replaceable]
    let since = Date(timeIntervalSince1970: 1_799_000_000)
    let until = Date(timeIntervalSince1970: 1_800_000_000)

    /// Ten cells of length 6, in the order a cover keeps them.
    static let ten = [
        "u4pruy", "u4pruv", "u4pruw", "u4prux", "u4prum", "u4prut", "u4pruq", "u4prur", "u4prus", "u4pruz"
    ]

    func cover(_ cells: some Sequence<String>) throws -> AreaCover {
        AreaCover(cells: try cells.map { text in try #require(Geohash(rawValue: text)) })
    }

    /// How many values `filter` holds across all its lists, as a relay counts them against its limit.
    func valueCount(_ filter: Filter) -> Int {
        (filter.ids?.count ?? 0) + (filter.authors?.count ?? 0) + (filter.kinds?.count ?? 0)
            + filter.tags.values.reduce(0) { $0 + $1.count }
    }

    // MARK: What a filter asks for

    @Test func aCoverAsksForItsCellsTopicsAndLabels() throws {
        let query = AreaPostQuery(topics: ["bikes"], labels: ["free"], since: since)

        let filters = try mapping.filters(
            in: try cover(Self.ten.prefix(3)), matching: query, maximumValuesPerFilter: 50, until: until, limit: 20
        )

        #expect(filters == [Filter(
            kinds: kinds,
            tags: ["g": ["u4pruy", "u4pruv", "u4pruw"], "t": ["bikes"], "l": ["free"]],
            since: since,
            until: until,
            limit: 20
        )])
    }

    @Test func everywhereAsksForNoCells() throws {
        let filters = try mapping.filters(in: .everywhere, matching: AreaPostQuery(), maximumValuesPerFilter: 50)

        #expect(filters == [Filter(kinds: kinds)])
    }

    // MARK: The relay's limit

    @Test func aCoverSplitsByThePublishedLimit() throws {
        // Ten cells and three kinds are 13 values: at most 8 in a filter leaves room for 5 cells in each.
        let filters = try mapping.filters(
            in: try cover(Self.ten), matching: AreaPostQuery(), maximumValuesPerFilter: 8
        )

        #expect(filters.map { $0.tags["g"] } == [Set(Self.ten[0..<5]), Set(Self.ten[5..<10])])
        #expect(filters.allSatisfy { $0.kinds == kinds })
    }

    @Test func aLongCoverIsntCutBelowThePublishedLimit() throws {
        let center = try #require(Coordinate(latitude: 12.97, longitude: 77.59))
        let cells = Geohash.cells(covering: Region(center: center, radius: .kilometers(3.5)), length: 6, limit: 200)
        let cover = AreaCover(cells: try #require(cells))
        #expect(cover.cells.count > 50)

        let filters = try mapping.filters(in: cover, matching: AreaPostQuery(), maximumValuesPerFilter: 200)

        #expect(filters.map { $0.tags["g"]?.count } == [cover.cells.count])
    }

    @Test(arguments: 5...16)
    func everyFilterKeepsToTheLimitAndTogetherTheyAskForTheSame(limit: Int) throws {
        // Ten cells, three kinds, three topics and two labels: 18 values.
        let query = AreaPostQuery(topics: ["bikes", "books", "lamps"], labels: ["free", "new"])

        let filters = try mapping.filters(in: try cover(Self.ten), matching: query, maximumValuesPerFilter: limit)

        for filter in filters {
            #expect(valueCount(filter) <= limit)
        }
        let asked = filters.flatMap { filter in
            (filter.tags["g"] ?? []).flatMap { cell in
                (filter.kinds ?? []).flatMap { kind in
                    (filter.tags["t"] ?? []).flatMap { topic in
                        (filter.tags["l"] ?? []).map { label in "\(cell) \(kind.rawValue) \(topic) \(label)" }
                    }
                }
            }
        }
        let everyCombination = Set(Self.ten.flatMap { cell in
            kinds.flatMap { kind in
                query.topics.flatMap { topic in
                    query.labels.map { label in "\(cell) \(kind.rawValue) \(topic) \(label)" }
                }
            }
        })
        #expect(asked.count == everyCombination.count)
        #expect(Set(asked) == everyCombination)
    }

    @Test func aLimitTooSmallForTheQueryIsUnsupported() throws {
        // Cells, kinds, topics and labels need one value each at least.
        let query = AreaPostQuery(topics: ["bikes"], labels: ["free"])

        #expect(throws: AreaPostError.unsupported) {
            try mapping.filters(in: try cover(Self.ten), matching: query, maximumValuesPerFilter: 3)
        }
        #expect(try mapping.filters(in: try cover(Self.ten), matching: query, maximumValuesPerFilter: 4).count == 30)
    }
}
