import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitModeration
import NamusKitPlaces
import Testing

/// A search of area posts: the area as cells, the category as one topic and the price as its bands, read page by
/// page until a page of matches or the scan limit, each listing checked on the device by the kit's one matcher.
@Suite(.timeLimit(.minutes(1)))
struct AreaListingServiceSearchTests {
    @Test("The standard policy pages 20, scans 300, lasts 30 days, sells for 7 and allows 700 m")
    func standardPolicy() {
        let policy = AreaListingService.Policy.standard
        #expect(policy.pageSize == 20)
        #expect(policy.scanLimit == 300)
        #expect(policy.cellBudget == AreaCover.defaultBudget)
        #expect(policy.lifetime == .seconds(30 * 86_400))
        #expect(policy.soldLifetime == .seconds(7 * 86_400))
        #expect(policy.areaTolerance == .meters(700))
    }

    @Test("The catalogue is the categories it was given, parents first")
    func categoriesAsGiven() async throws {
        let fixture = AreaListingFixture()
        let categories = try await fixture.service.categories()
        #expect(categories.map(\.id.rawValue) == ["vehicles", "cars", "bicycles"])
    }
}

// MARK: Scanning pages

extension AreaListingServiceSearchTests {
    /// Thirty bicycles, the newest first, every third a tandem.
    static let thirty = (1...30).map { number in
        AreaListingFixture.post(number, title: number.isMultiple(of: 3) ? "Tandem bicycle" : "Road bicycle")
    }

    /// The identifiers of the listings numbered `numbers`, as the area names them.
    static func ids(_ numbers: Int...) -> [String] {
        numbers.map { "other-address-\($0)" }
    }

    /// A read of a page the area was asked.
    struct PageRead {
        let cover: AreaCover
        let query: AreaPostQuery
        let cursor: AreaPost<Listing>.Page.Cursor?
    }

    /// The reads of pages the area was asked, in order.
    static func pageReads(of area: InMemoryAreaPostService<Listing>) async -> [PageRead] {
        await area.requests.compactMap { request in
            guard case .page(let cover, let query, let cursor) = request else { return nil }
            return PageRead(cover: cover, query: query, cursor: cursor)
        }
    }

    @Test("A search reads page after page until it has a page of matches, and goes on from there")
    func searchFillsAPageAcrossScans() async throws {
        let fixture = AreaListingFixture(posts: Self.thirty, pageSize: 5, policy: .init(pageSize: 4))
        let query = ListingQuery(text: "tandem", sort: .newest)

        let first = try await fixture.service.search(query, page: nil)
        #expect(first.listings.map(\.id.rawValue) == Self.ids(3, 6, 9, 12, 15))
        #expect(first.totalCount == nil)
        let mark = try #require(first.nextPage)
        #expect(await Self.pageReads(of: fixture.area).count == 3)

        let second = try await fixture.service.search(query, page: mark)
        #expect(second.listings.map(\.id.rawValue) == Self.ids(18, 21, 24, 27, 30))
        #expect(second.nextPage == nil)
        #expect(await Self.pageReads(of: fixture.area).dropFirst(3).first?.cursor?.rawValue == mark)
    }

    @Test("A search that reads its scan limit gives the matches it found, short, with where to go on")
    func scanLimitReturnsShortPageWithCursor() async throws {
        let fixture = AreaListingFixture(posts: Self.thirty, pageSize: 5, policy: .init(pageSize: 4, scanLimit: 10))

        let results = try await fixture.service.search(ListingQuery(text: "tandem", sort: .newest), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(3, 6, 9))
        #expect(results.nextPage != nil)
        #expect(await Self.pageReads(of: fixture.area).count == 2)
    }

    @Test("A page the area gives empty, with more after it, ends the search with where to go on")
    func emptyPageWithMoreHandsItsCursorBack() async throws {
        let cursor = try #require(AreaPost<Listing>.Page.Cursor(rawValue: "after-unreadable"))
        let unreadable = AreaPost<Listing>.Page(posts: [], next: cursor, isComplete: true)
        let older = AreaPost<Listing>.Page(posts: [AreaListingFixture.post(1)], next: nil, isComplete: true)
        let service = AreaListingService(
            owner: Samples.seller,
            area: ScriptedPagesArea(pages: [unreadable, older]),
            categories: AreaListingFixture.tree,
            indexing: AreaListingFixture.indexing,
            store: InMemoryFileStore(),
            now: { Samples.now }
        )
        let query = ListingQuery(sort: .newest)

        let first = try await service.search(query, page: nil)
        #expect(first.listings.isEmpty)
        let mark = try #require(first.nextPage)
        let second = try await service.search(query, page: mark)

        #expect(mark == "after-unreadable")
        #expect(second.listings.map(\.id.rawValue) == Self.ids(1))
        #expect(second.nextPage == nil)
    }

    @Test("A page mark the area never gave is malformed")
    func unknownPageMarkIsMalformed() async {
        let fixture = AreaListingFixture(posts: Self.thirty)
        await #expect(throws: ListingsError.malformed) {
            try await fixture.service.search(ListingQuery(), page: "")
        }
    }
}

// MARK: Narrowing on the area, checking on the device

extension AreaListingServiceSearchTests {
    @Test("A price is narrowed by the bands it reaches, and each listing's price checked exactly on the device")
    func priceFilteredOnPhoneAndNarrowedByBands() async throws {
        let fixture = AreaListingFixture(posts: [
            AreaListingFixture.post(1, price: 450),
            AreaListingFixture.post(2, price: 300),
            AreaListingFixture.post(3, price: 550),
            AreaListingFixture.post(4, price: 2_000)
        ])
        let query = ListingQuery(price: .init(lower: 400, upper: 600), sort: .newest)

        let results = try await fixture.service.search(query, page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1, 3))
        let read = try #require(await Self.pageReads(of: fixture.area).first)
        #expect(read.query.labels == ["price:EUR:200", "price:EUR:500"])
    }

    @Test("A span of prices over more than twelve bands isn't narrowed on the area")
    func wideSpanNotNarrowed() async throws {
        let fixture = AreaListingFixture(posts: [AreaListingFixture.post(1, price: 450)])

        let results = try await fixture.service.search(ListingQuery(price: .init(upper: 1_000_000)), page: nil)

        #expect(results.listings.count == 1)
        #expect(try #require(await Self.pageReads(of: fixture.area).first).query.labels.isEmpty)
    }

    @Test("A category is read as its one topic, which finds the listings in it and under it")
    func categoryOneTopicFindsSubtree() async throws {
        let fixture = AreaListingFixture(posts: [
            AreaListingFixture.post(1, in: AreaListingFixture.cars),
            AreaListingFixture.post(2, in: AreaListingFixture.bicycles),
            AreaListingFixture.post(3, in: AreaListingFixture.vehicles)
        ])

        let results = try await fixture.service.search(
            ListingQuery(categoryID: AreaListingFixture.vehicles.id, sort: .newest),
            page: nil
        )

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1, 3))
        #expect(try #require(await Self.pageReads(of: fixture.area).first).query.topics == ["vehicles"])
    }

    @Test("Around a point, the area reads the cells that cover the circle, and the device keeps those within reach")
    func aroundUsesCoverThenDistance() async throws {
        let town = AreaListingFixture.town
        let radius = Distance.meters(100)
        let cover = AreaCover(Region(center: town, radius: radius))
        // A cell of the cover whose centre is beyond the radius and the policy's 700 m.
        let far = try #require(cover.cells.map(\.center).first { town.distance(to: $0) > .meters(800) })
        let fixture = AreaListingFixture(posts: [
            AreaListingFixture.post(1, at: town),
            AreaListingFixture.post(2, at: far),
            AreaListingFixture.post(3, at: town.north(50_000))
        ])

        let results = try await fixture.service.search(ListingQuery(area: .around(town, radius: radius)), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1))
        #expect(try #require(await Self.pageReads(of: fixture.area).first).cover == cover)
    }

    @Test("A region the app knows is read as its cells; one it doesn't is read everywhere and checked on the device")
    func regionsByTheirCells() async throws {
        let cell = Geohash(AreaListingFixture.town, length: 5)
        let fixture = AreaListingFixture(posts: [AreaListingFixture.post(1)])

        _ = try await fixture.service.search(ListingQuery(area: .region(cell.rawValue)), page: nil)
        _ = try await fixture.service.search(ListingQuery(area: .region("Not a cell")), page: nil)

        let reads = await Self.pageReads(of: fixture.area)
        #expect(reads.map(\.cover) == [AreaCover(cells: [cell]), .everywhere])
    }

    @Test("A region whose cell no listing is filed in, shorter than 3 or longer than 6, is read everywhere")
    func aRegionOfNoFilingLengthIsReadEverywhere() async throws {
        let fixture = AreaListingFixture(posts: [AreaListingFixture.post(1)])
        let codes = [2, 7].map { Geohash(AreaListingFixture.town, length: $0).rawValue }

        for code in codes {
            _ = try await fixture.service.search(ListingQuery(area: .region(code)), page: nil)
        }

        let reads = await Self.pageReads(of: fixture.area)
        #expect(reads.map(\.cover) == [.everywhere, .everywhere])
    }

    @Test("Where listings keep no region code, a region with no cells they're filed in is unsupported, and isn't read")
    func aRegionTheDeviceCantCheckIsUnsupported() async throws {
        let fixture = AreaListingFixture(posts: [AreaListingFixture.post(1)], listingsCarryRegionCodes: false)
        let cell = Geohash(AreaListingFixture.town, length: 5)
        let codes = ["Not a cell"] + [2, 7].map { Geohash(AreaListingFixture.town, length: $0).rawValue }

        for code in codes {
            await #expect(throws: ListingsError.unsupported, "\(code)") {
                try await fixture.service.search(ListingQuery(area: .region(code)), page: nil)
            }
        }
        let results = try await fixture.service.search(ListingQuery(area: .region(cell.rawValue)), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1))
        #expect(await Self.pageReads(of: fixture.area).map(\.cover) == [AreaCover(cells: [cell])])
    }

    @Test("A region the app knows finds the listings filed in its cells, whatever region they name")
    func knownRegionFindsItsCells() async throws {
        let cell = Geohash(AreaListingFixture.town, length: 5)
        let fixture = AreaListingFixture(posts: [
            AreaListingFixture.post(1),
            AreaListingFixture.post(2, at: AreaListingFixture.town.north(50_000))
        ])

        let results = try await fixture.service.search(ListingQuery(area: .region(cell.rawValue)), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1))
    }

    @Test("A listing the person may not see is never in the results, and one behind a warning comes with it")
    func hiddenNeverReturned() async throws {
        let blockedSeller = PersonID.sample("seller-2")
        let visibility = try await VisibilityFixture.visibility(
            blocking: [.person(blockedSeller)],
            denying: ["other-address-4"],
            labels: [
                VisibilityFixture.label("removed", on: "other-address-3"),
                VisibilityFixture.label("warning", on: "other-address-5"),
                VisibilityFixture.label("removed", on: "other-address-6", by: Samples.stranger)
            ]
        )
        let fixture = AreaListingFixture(
            posts: [
                AreaListingFixture.post(1),
                AreaListingFixture.post(2, by: blockedSeller),
                AreaListingFixture.post(3),
                AreaListingFixture.post(4),
                AreaListingFixture.post(5),
                AreaListingFixture.post(6)
            ],
            visibility: visibility
        )

        let results = try await fixture.service.search(ListingQuery(sort: .newest), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1, 5, 6))
        #expect(results.listings.map(\.warning) == [nil, ContentWarning(source: .operator), nil])
    }

    @Test("Listings the person may not see fill no page: the search reads on until a page holds those they may")
    func hiddenFillNoPage() async throws {
        let visibility = try await VisibilityFixture.visibility(blocking: [.word("tandem")])
        let fixture = AreaListingFixture(
            posts: Self.thirty, pageSize: 5, policy: .init(pageSize: 5), visibility: visibility
        )

        let results = try await fixture.service.search(ListingQuery(sort: .newest), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1, 2, 4, 5, 7, 8, 10))
        #expect(results.nextPage != nil)
        #expect(await Self.pageReads(of: fixture.area).count == 2)
    }

    @Test("Prices and distance order the page that was read; the newest keeps the area's order")
    func sortsThePageRead() async throws {
        let town = AreaListingFixture.town
        let fixture = AreaListingFixture(posts: [
            AreaListingFixture.post(1, price: 300, at: town.north(400)),
            AreaListingFixture.post(2, price: 100, at: town.north(200)),
            AreaListingFixture.post(3, price: nil, at: town),
            AreaListingFixture.post(4, price: 200, at: town.north(300))
        ])
        let around = ListingQuery.Area.around(town, radius: .kilometers(1))

        func order(_ sort: ListingQuery.Sort) async throws -> [String] {
            let results = try await fixture.service.search(ListingQuery(area: around, sort: sort), page: nil)
            return results.listings.map(\.id.rawValue)
        }

        #expect(try await order(.newest) == Self.ids(1, 2, 3, 4))
        #expect(try await order(.priceLowToHigh) == Self.ids(2, 4, 1, 3))
        #expect(try await order(.priceHighToLow) == Self.ids(1, 4, 2, 3))
        #expect(try await order(.nearest) == Self.ids(3, 2, 4, 1))
    }

    @Test("Only live listings are found: a sold one is left out")
    func soldNotFound() async throws {
        var sold = AreaListingFixture.post(2)
        sold.body.state = .closed
        sold.body.closing = Listing.Closing(outcome: .completed, closedDate: Samples.now)
        let fixture = AreaListingFixture(posts: [AreaListingFixture.post(1), sold])

        let results = try await fixture.service.search(ListingQuery(sort: .newest), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1))
    }
}
