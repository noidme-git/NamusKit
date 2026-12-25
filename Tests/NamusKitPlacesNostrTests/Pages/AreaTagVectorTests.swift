import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// The relay vectors' `area-tags` area: the tags an area post's event carries for its place and what it's about, and
/// the filters that read fixed covers of cells, as ``AreaEventMapping`` makes them, so a relay's tests can check that
/// its policy takes every chain of cells the kit writes and its read budget every filter the kit sends. Each case's
/// `input.operation` names what it checks: `tags` or `filters`.
///
/// The feed's codec writes no tags of its own, so a case's tags are only the mapping's, and each tag sample holds them
/// worked out by hand. A filter case's cells are given, never worked out from a region, so the area doesn't hang on
/// the covering, which the `geohash` area pins; ``AreaFiltersTests`` pins how a split cuts the lists.
struct AreaTagVectorTests {
    /// The key whose posts the tag cases are: a test key, which protects nothing.
    static let author = PrivateKey(testSeed: "area-author")
    /// Two people a filter case reads the posts of, by their test keys.
    static let readers = [PrivateKey(testSeed: "area-reader-one"), PrivateKey(testSeed: "area-reader-two")]
    /// 15 January 2027, 08:00:00 UTC, and 15 February 2027 at the same time, in seconds since 1970.
    static let midJanuary = 1_800_000_000
    static let midFebruary = 1_802_678_400

    /// A cell of length 6 and the eight around it, in the order north, north-east, east, south-east, south,
    /// south-west, west and north-west, worked out from the cell's bounds by hand.
    static let block = ["u4pruy", "u4pruz", "u4prvp", "u4prvn", "u4prvj", "u4pruv", "u4prut", "u4pruw", "u4prux"]
    /// The cells the block's cells are in at lengths 4 and 5, each once, in the order a cover adds them.
    static let blockParents = ["u4pr", "u4pru", "u4prv"]

    // MARK: Tags

    /// One post: where it's filed, what it's about, how it's kept, and the tags the mapping gives it, by hand.
    struct TagSample: Sendable, CustomTestStringConvertible {
        let name: String
        /// The cell the post is about, and the lengths of its chain.
        let cell: String
        let lengths: ClosedRange<Int>
        var topics: [String] = []
        var labels: [String] = []
        var namespace = "ugc"
        /// The key of a replaceable post; nil for a stored one.
        var key: String?
        /// When it expires, in seconds since 1970; nil for a post that lasts.
        var expiration: Int?
        /// The event's tags.
        let tags: [[String]]

        var testDescription: String { name }
    }

    static let tagSamples = [
        TagSample(
            name: "tags-chain-lengths-3-to-6",
            cell: "u4pruy",
            lengths: 3...6,
            tags: [["g", "u4p"], ["g", "u4pr"], ["g", "u4pru"], ["g", "u4pruy"]]
        ),
        TagSample(name: "tags-one-cell-length-6", cell: "u4pruy", lengths: 6...6, tags: [["g", "u4pruy"]]),
        TagSample(
            name: "tags-chain-lengths-4-to-5-of-a-finer-cell",
            cell: "u4pruy",
            lengths: 4...5,
            tags: [["g", "u4pr"], ["g", "u4pru"]]
        ),
        TagSample(
            name: "tags-chain-lengths-1-to-6",
            cell: "s4r1gw",
            lengths: 1...6,
            tags: [["g", "s"], ["g", "s4"], ["g", "s4r"], ["g", "s4r1"], ["g", "s4r1g"], ["g", "s4r1gw"]]
        ),
        TagSample(
            name: "tags-topics-and-labels",
            cell: "u4pruy",
            lengths: 5...6,
            topics: ["books", "bikes"],
            labels: ["used", "free"],
            tags: [
                ["g", "u4pru"], ["g", "u4pruy"], ["t", "bikes"], ["t", "books"],
                ["L", "ugc"], ["l", "free", "ugc"], ["l", "used", "ugc"]
            ]
        ),
        TagSample(
            name: "tags-labels-under-a-namespace-of-their-own",
            cell: "u4pruy",
            lengths: 6...6,
            labels: ["condition:good"],
            namespace: "org.example.goods",
            tags: [["g", "u4pruy"], ["L", "org.example.goods"], ["l", "condition:good", "org.example.goods"]]
        ),
        TagSample(
            name: "tags-topic-in-devanagari",
            cell: "s4r1gw",
            lengths: 6...6,
            topics: ["साइकिल"],
            tags: [["g", "s4r1gw"], ["t", "साइकिल"]]
        ),
        TagSample(
            name: "tags-replaceable-with-an-expiry",
            cell: "u4pruy",
            lengths: 4...6,
            topics: ["lost-and-found"],
            key: "blue-umbrella",
            expiration: midFebruary,
            tags: [
                ["d", "blue-umbrella"], ["g", "u4pr"], ["g", "u4pru"], ["g", "u4pruy"], ["t", "lost-and-found"],
                ["expiration", "1802678400"]
            ]
        )
    ]

    @Test(arguments: tagSamples)
    func aPostCarriesTheTagsWorkedOutForIt(_ sample: TagSample) throws {
        #expect(try Self.tags(for: sample) == sample.tags)
    }

    /// The tags of the event the mapping makes for `sample`'s post, each as its fields.
    static func tags(for sample: TagSample) throws -> [[String]] {
        let mapping = AreaEventMapping(codec: NoticeCodec(), labelNamespace: sample.namespace)
        let cell = try #require(Geohash(rawValue: sample.cell))
        var persistence = AreaPost<Notice>.Persistence.stored
        if let key = sample.key {
            persistence = .replaceable(try #require(AreaPost<Notice>.Key(rawValue: key)))
        }
        let draft = AreaPost<Notice>.Draft(
            body: Notice(text: "A notice"),
            scope: AreaScope(cell, lengths: sample.lengths),
            persistence: persistence,
            topics: Set(sample.topics),
            labels: Set(sample.labels),
            expirationDate: sample.expiration.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
        let date = Date(timeIntervalSince1970: TimeInterval(midJanuary))
        return try mapping.event(for: draft, author: author.publicKey, createdAt: date).tags.map(\.fields)
    }

    // MARK: Filters

    /// One read: the cells of a fixed cover, what it asks for besides them, and the relay's limit.
    struct FilterSample: Sendable, CustomTestStringConvertible {
        let name: String
        /// The cover's cells, in its order; none for everywhere.
        let cells: [String]
        var kinds: Set<Event.Kind> = [NoticeCodec.stored]
        /// The keys of the people it reads the posts of; nil for anyone.
        var authors: [PublicKey]?
        var topics: [String] = []
        var labels: [String] = []
        /// Its earliest and latest dates, in seconds since 1970, and how many stored posts each filter asks for.
        var since: Int?
        var until: Int?
        var limit: Int?
        var maximumValuesPerFilter = 50

        var testDescription: String { name }
    }

    static let filterSamples = [
        FilterSample(name: "filters-one-cell", cells: ["u4pruy"]),
        FilterSample(name: "filters-a-cell-and-the-eight-around-it", cells: block),
        FilterSample(name: "filters-a-block-with-its-parents", cells: block + blockParents),
        FilterSample(name: "filters-everywhere", cells: []),
        FilterSample(
            name: "filters-topics-labels-dates-and-limit",
            cells: block,
            topics: ["books", "bikes"],
            labels: ["free"],
            since: midJanuary,
            until: midFebruary,
            limit: 100
        ),
        FilterSample(
            name: "filters-the-posts-of-two-people",
            cells: ["u4pruy"],
            authors: readers.map(\.publicKey)
        ),
        FilterSample(
            name: "filters-the-posts-of-two-people-everywhere",
            cells: [],
            authors: readers.map(\.publicKey)
        ),
        FilterSample(
            name: "filters-several-kinds",
            cells: block,
            kinds: [NoticeCodec.stored, NoticeCodec.ephemeral, NoticeCodec.replaceable]
        ),
        FilterSample(
            name: "filters-split-to-the-relays-limit",
            cells: block + blockParents,
            topics: ["bikes"],
            maximumValuesPerFilter: 6
        ),
        FilterSample(
            name: "filters-every-list-split-to-the-relays-limit",
            cells: block,
            kinds: [NoticeCodec.stored, NoticeCodec.replaceable],
            topics: ["books", "bikes"],
            labels: ["used", "free"],
            maximumValuesPerFilter: 5
        )
    ]

    @Test(arguments: filterSamples)
    func eachFilterStaysWithinTheRelaysLimitAndTogetherTheyAskForTheWholeCover(_ sample: FilterSample) throws {
        let filters = try Self.filters(for: sample)

        // Checked as a relay's read budget counts them: every value of every list in one filter.
        for filter in filters {
            let values = (filter.authors?.count ?? 0) + (filter.kinds?.count ?? 0)
                + filter.tags.values.reduce(0) { $0 + $1.count }
            #expect(values <= sample.maximumValuesPerFilter)
        }
        let cells = Set(filters.flatMap { $0.tags["g"] ?? [] })
        #expect(cells == Set(sample.cells))
        #expect(Set(filters.flatMap { $0.kinds ?? [] }) == sample.kinds)
    }

    /// The filters the mapping makes for `sample`'s read.
    static func filters(for sample: FilterSample) throws -> [Filter] {
        let mapping = AreaEventMapping(codec: NoticeCodec(kinds: sample.kinds))
        let cover = AreaCover(cells: try sample.cells.map { try #require(Geohash(rawValue: $0)) })
        var authors: Set<PersonID>?
        if let keys = sample.authors {
            authors = Set(try keys.map { try #require(PersonID(rawValue: $0.npub)) })
        }
        let query = AreaPostQuery(
            topics: Set(sample.topics),
            labels: Set(sample.labels),
            authors: authors,
            since: sample.since.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
        return try mapping.filters(
            in: cover,
            matching: query,
            maximumValuesPerFilter: sample.maximumValuesPerFilter,
            until: sample.until.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            limit: sample.limit
        )
    }

    // MARK: The area

    @Test func theAreaTagsAreaIsWhatTheKitMakes() throws {
        let tagCases = try Self.tagSamples.map { sample in
            RelayVectors.Case(
                sample.name, input: TagsInput(sample), expect: TagsExpect(tags: try Self.tags(for: sample))
            )
        }
        let filterCases = try Self.filterSamples.map { sample in
            RelayVectors.Case(
                sample.name, input: FiltersInput(sample), expect: FiltersExpect(filters: try Self.filters(for: sample))
            )
        }
        try RelayVectors.check(area: "area-tags", tagCases + filterCases)
    }
}

/// A post's place and what it's about: `operation` is `tags`. Its topics and labels are in the order of their bytes,
/// and `key` and `expiration` are there only when the post has them.
private struct TagsInput: Encodable, Sendable {
    let operation = "tags"
    let cell: String
    let shortest: Int
    let longest: Int
    let topics: [String]
    let labels: [String]
    let namespace: String
    let key: String?
    let expiration: Int?

    init(_ sample: AreaTagVectorTests.TagSample) {
        cell = sample.cell
        shortest = sample.lengths.lowerBound
        longest = sample.lengths.upperBound
        topics = sample.topics.sorted()
        labels = sample.labels.sorted()
        namespace = sample.namespace
        key = sample.key
        expiration = sample.expiration
    }
}

/// A read of a fixed cover: `operation` is `filters`. Its lists are in order, the cells as the cover keeps them and the
/// rest by their bytes, or by value for the kinds, and `authors`, `since`, `until` and `limit` are there only when the
/// read sets them.
private struct FiltersInput: Encodable, Sendable {
    let operation = "filters"
    let cells: [String]
    let kinds: [Int]
    let authors: [String]?
    let topics: [String]
    let labels: [String]
    let since: Int?
    let until: Int?
    let limit: Int?
    let maximumValuesPerFilter: Int

    init(_ sample: AreaTagVectorTests.FilterSample) {
        cells = sample.cells
        kinds = sample.kinds.map(\.rawValue).sorted()
        authors = sample.authors?.map { $0.hexEncodedString() }.sorted()
        topics = sample.topics.sorted()
        labels = sample.labels.sorted()
        since = sample.since
        until = sample.until
        limit = sample.limit
        maximumValuesPerFilter = sample.maximumValuesPerFilter
    }
}

/// The event's tags, in order, each as its fields.
private struct TagsExpect: Encodable, Sendable {
    let tags: [[String]]
}

/// The filters, in order, each as a `REQ` message carries it.
private struct FiltersExpect: Encodable, Sendable {
    let filters: [Filter]
}
