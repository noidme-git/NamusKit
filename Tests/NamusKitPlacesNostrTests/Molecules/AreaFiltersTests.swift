import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// The filters that read an area for a query: the cover's cells as `#g`, the topics as `#t`, the labels as `#l` under
/// the feed's namespace as `#L`, the feed's kinds, and the query's people as their keys, split so that no filter holds
/// more values than the relay publishes, and none of their own maximum.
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
            tags: ["g": ["u4pruy", "u4pruv", "u4pruw"], "t": ["bikes"], "l": ["free"], "L": ["ugc"]],
            since: since,
            until: until,
            limit: 20
        )])
    }

    @Test func everywhereAsksForNoCells() throws {
        let filters = try mapping.filters(in: .everywhere, matching: AreaPostQuery(), maximumValuesPerFilter: 50)

        #expect(filters == [Filter(kinds: kinds)])
    }

    @Test func aLabelIsAskedForOnlyUnderTheFeedsNamespace() throws {
        // NIP-32: a label is its namespace's, so another app's "free" isn't this feed's.
        let goods = AreaEventMapping(codec: NoticeCodec(), labelNamespace: "org.example.goods")
        let anotherApps = AreaEventMapping(codec: NoticeCodec(), labelNamespace: "ugc")
        let alice = PrivateKey(testSeed: "alice")

        let filters = try goods.filters(
            in: .everywhere, matching: AreaPostQuery(labels: ["free"]), maximumValuesPerFilter: 50
        )

        let filter = try #require(filters.first)
        #expect(filters.count == 1)
        #expect(filter.matches(try post(by: alice, in: goods, labels: ["free"])))
        #expect(!filter.matches(try post(by: alice, in: anotherApps, labels: ["free"])))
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
        // Ten cells, three kinds, three topics, two labels and their namespace: 19 values.
        let query = AreaPostQuery(topics: ["bikes", "books", "lamps"], labels: ["free", "new"])

        let filters = try mapping.filters(in: try cover(Self.ten), matching: query, maximumValuesPerFilter: limit)

        for filter in filters {
            #expect(valueCount(filter) <= limit)
            #expect(filter.tags["L"] == ["ugc"])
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
        // Cells, kinds, topics, labels and the labels' namespace need one value each at least.
        let query = AreaPostQuery(topics: ["bikes"], labels: ["free"])

        #expect(throws: AreaPostError.unsupported) {
            try mapping.filters(in: try cover(Self.ten), matching: query, maximumValuesPerFilter: 4)
        }
        #expect(try mapping.filters(in: try cover(Self.ten), matching: query, maximumValuesPerFilter: 5).count == 30)
    }

    // MARK: People

    /// A post by `key`, filed in the first of the ten cells, with `labels`.
    func post(
        by key: PrivateKey, in mapping: AreaEventMapping<NoticeCodec>, labels: Set<String> = []
    ) throws -> Event {
        let scope = AreaScope(try #require(Geohash(rawValue: Self.ten[0])), lengths: 6...6)
        let draft = AreaPost<Notice>.Draft(
            body: Notice(text: "Found: a blue umbrella"), scope: scope, labels: labels
        )
        return try mapping.event(for: draft, author: key.publicKey, createdAt: until).signed(with: key)
    }

    @Test func aQuerysPeopleBecomeHexAuthorsAndBack() throws {
        // NIP-19's sample: the npub of the key in hex.
        let sample = try #require(PersonID(rawValue: "npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg"))
        let alice = PrivateKey(testSeed: "alice")
        let alicesID = try #require(PersonID(rawValue: alice.publicKey.npub))

        let query = AreaPostQuery(authors: [sample, alicesID])
        let oneCell = try cover(Self.ten.prefix(1))
        let filters = try mapping.filters(in: oneCell, matching: query, maximumValuesPerFilter: 50)

        let filter = try #require(filters.first)
        #expect(filters.count == 1)
        #expect(filter.authors?.map { $0.hexEncodedString() }.sorted() == [
            "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e", alice.publicKey.hexEncodedString()
        ].sorted())
        let alicesPost = try post(by: alice, in: mapping)
        #expect(filter.matches(alicesPost))
        #expect(mapping.post(from: alicesPost)?.author == alicesID)
    }

    @Test func anAppsOwnPeopleMapToTheirKeysAndBack() throws {
        let alice = PrivateKey(testSeed: "alice")
        let contact = try #require(PersonID(rawValue: "contact-1"))
        let people = PersonKeys(
            key: { $0 == contact ? alice.publicKey : nil }, person: { $0 == alice.publicKey ? contact : nil }
        )
        let contacts = AreaEventMapping(codec: NoticeCodec(), people: people)

        let filters = try contacts.filters(
            in: .everywhere, matching: AreaPostQuery(authors: [contact]), maximumValuesPerFilter: 50
        )

        #expect(filters.map(\.authors) == [[alice.publicKey]])
        #expect(contacts.post(from: try post(by: alice, in: contacts))?.author == contact)
        #expect(contacts.post(from: try post(by: PrivateKey(testSeed: "bob"), in: contacts)) == nil)
    }

    @Test func aPersonWithNoKeyIsInvalid() throws {
        // Under the neutral mapping, a person's ID is their key's npub.
        let query = AreaPostQuery(authors: [try #require(PersonID(rawValue: "alice@example.com"))])

        #expect(throws: AreaPostError.invalid(field: "authors")) {
            try mapping.filters(in: .everywhere, matching: query, maximumValuesPerFilter: 50)
        }
    }

    @Test func aQueryForNoOneAsksForNothing() throws {
        let noOne = AreaPostQuery(authors: [])
        let filters = try mapping.filters(in: .everywhere, matching: noOne, maximumValuesPerFilter: 50)

        #expect(filters.isEmpty)
    }

    @Test func manyPeopleSplitByTheLimitToo() throws {
        let keys = (1...12).map { PrivateKey(testSeed: "person \($0)").publicKey }
        let people = try keys.map { try #require(PersonID(rawValue: $0.npub)) }

        let filters = try mapping.filters(
            in: try cover(Self.ten.prefix(1)), matching: AreaPostQuery(authors: Set(people)), maximumValuesPerFilter: 8
        )

        // One cell and three kinds leave room for four authors in each filter.
        #expect(filters.map { $0.authors?.count } == [4, 4, 4])
        #expect(Set(filters.flatMap { $0.authors ?? [] }) == Set(keys))
    }
}
