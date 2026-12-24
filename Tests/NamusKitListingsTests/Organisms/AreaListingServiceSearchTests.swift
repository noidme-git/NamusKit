import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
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

    @Test("A listing the app hides is never in the results")
    func hiddenNeverReturned() async throws {
        let fixture = AreaListingFixture(
            posts: [
                AreaListingFixture.post(1),
                AreaListingFixture.post(2, title: "Hidden bicycle"),
                AreaListingFixture.post(3)
            ],
            hiding: { $0.content.title.hasPrefix("Hidden") }
        )

        let results = try await fixture.service.search(ListingQuery(sort: .newest), page: nil)

        #expect(results.listings.map(\.id.rawValue) == Self.ids(1, 3))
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

// MARK: One listing, and the person's own

extension AreaListingServiceSearchTests {
    /// The marketplace's decisions: `decision` on the listing `id`, when it's among those asked about.
    static func decisions(
        _ decision: ModerationDecision,
        for id: String,
        among ids: Set<Listing.ID>
    ) -> [Listing.ID: ModerationDecision] {
        ids.filter { $0.rawValue == id }.reduce(into: [:]) { decisions, id in decisions[id] = decision }
    }

    @Test("A listing is read at its address, unless the app hides it, with the marketplace's decision on it")
    func listingReadsTheAreaThenHidingThenModeration() async throws {
        let removal = ModerationDecision(outcome: .removed, decisionDate: Samples.now)
        let fixture = AreaListingFixture(
            posts: [
                AreaListingFixture.post(1),
                AreaListingFixture.post(2, title: "Hidden bicycle"),
                AreaListingFixture.post(3)
            ],
            hiding: { $0.content.title.hasPrefix("Hidden") },
            moderation: { ids in Self.decisions(removal, for: "other-address-3", among: ids) }
        )

        let listing = try await fixture.service.listing(.sample("other-address-1"))
        #expect(listing.state == .live)
        #expect(listing.owner == Samples.stranger)
        #expect(listing.revision == "other-post-1")
        #expect(listing.postedDate == Samples.now.addingTimeInterval(-60))
        let removed = try await fixture.service.listing(.sample("other-address-3"))
        #expect(removed.state == .removed)
        #expect(removed.moderation == removal)
        await #expect(throws: ListingsError.notFound) {
            try await fixture.service.listing(.sample("other-address-2"))
        }
        await #expect(throws: ListingsError.notFound) { try await fixture.service.listing(.sample("nowhere")) }
    }

    @Test("The person's own listings are those the area serves, and those the journal keeps that it doesn't")
    func ownListingsMergeJournal() async throws {
        let removal = ModerationDecision(outcome: .removed, decisionDate: Samples.now)
        var elsewhere = AreaListingFixture.post(1, by: Samples.seller)
        elsewhere.expirationDate = Samples.day(60)
        let fixture = AreaListingFixture(
            posts: [elsewhere, AreaListingFixture.post(2)],
            moderation: { ids in Self.decisions(removal, for: "other-address-1", among: ids) }
        )
        let service = fixture.service
        let content = AreaListingFixture.content()
        let bicycles = AreaListingFixture.bicycles.id
        let expiring = try await service.create(in: bicycles, content, key: .sample("write-1"))
        fixture.clock.advance(by: .seconds(25 * 86_400))
        let live = try await service.create(in: bicycles, content, key: .sample("write-2"))
        let paused = try await service.create(in: bicycles, content, key: .sample("write-3"))
        _ = try await service.apply(.pause, to: paused.id, closing: nil, key: .sample("write-4"))
        let withdrawn = try await service.create(in: bicycles, content, key: .sample("write-5"))
        _ = try await service.apply(.close, to: withdrawn.id, closing: nil, key: .sample("write-6"))
        await fixture.area.setHoldsForReview(true)
        let held = try await service.create(in: bicycles, content, key: .sample("write-7"))
        fixture.clock.advance(by: .seconds(6 * 86_400))

        let own = try await service.ownListings(page: nil)

        let states = Dictionary(uniqueKeysWithValues: own.listings.map { ($0.id, $0.state) })
        #expect(states == [
            .sample("other-address-1"): .removed,
            live.id: .live,
            paused.id: .paused,
            withdrawn.id: .closed,
            held.id: .inReview,
            expiring.id: .expired
        ])
        #expect(own.nextPage == nil)
        let read = try #require(await Self.pageReads(of: fixture.area).first)
        #expect(read.cover == .everywhere)
        #expect(read.query.authors == [Samples.seller])
    }

    @Test("A listing that expired is still the person's on the device that posted it, after a relaunch too")
    func expiredStillOwnedOnThisDevice() async throws {
        let fixture = AreaListingFixture()
        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        fixture.clock.advance(by: .seconds(31 * 86_400))

        let own = try await fixture.service.ownListings(page: nil)
        let relaunched = try await fixture.relaunched().ownListings(page: nil)

        #expect(own.listings.map(\.id) == [listing.id])
        #expect(own.listings.map(\.state) == [.expired])
        #expect(relaunched.listings == own.listings)
        #expect(await fixture.area.posts.isEmpty)
    }

    @Test("A sold listing is still the person's, with who bought it, once its post expires, after a relaunch too")
    func soldStillOwnedAfterItsExpiry() async throws {
        let fixture = AreaListingFixture()
        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        fixture.clock.advance(by: .seconds(2 * 86_400))
        let deal = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.day(2))
        _ = try await fixture.service.apply(.close, to: listing.id, closing: deal, key: .sample("write-2"))
        fixture.clock.advance(by: .seconds(8 * 86_400))

        let own = try await fixture.service.ownListings(page: nil)
        let relaunched = try await fixture.relaunched().ownListings(page: nil)

        #expect(await fixture.area.posts.isEmpty)
        #expect(own.listings.map(\.id) == [listing.id])
        #expect(own.listings.map(\.state) == [.closed])
        #expect(own.listings.map(\.closing) == [deal])
        #expect(relaunched.listings == own.listings)
    }

    @Test("A listing held for review that the area serves later is listed once, as the area serves it")
    func reviewedListingListedOnce() async throws {
        let fixture = AreaListingFixture()
        await fixture.area.setHoldsForReview(true)
        let held = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        let draft = try #require(await AreaListingServiceWriteTests.publications(of: fixture.area).first?.draft)
        await fixture.area.receive(AreaPost(
            id: .sample("approved-1"),
            author: Samples.seller,
            address: .sample(held.id.rawValue),
            scope: draft.scope,
            creationDate: Samples.now,
            expirationDate: draft.expirationDate,
            body: draft.body
        ))

        let own = try await fixture.service.ownListings(page: nil)

        #expect(own.listings.map(\.id) == [held.id])
        #expect(own.listings.map(\.state) == [.live])
    }
}
