import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// Searching and paging, offers, saved searches, saved listings and loaded options, and what a backend without a part
/// answers.
extension InMemoryListingServiceTests {
    static let colour = ListingAttribute.Key.sample("colour")

    /// A live listing in `category`, priced in euros, in `regionCode`.
    static func listing(
        _ id: String,
        title: String,
        in category: ListingCategory.ID = Samples.bicycles,
        amount: Decimal,
        attributes: [ListingAttribute.Key: AttributeValue] = [:],
        regionCode: String,
        state: Listing.State = .live,
        expirationDate: Date? = nil
    ) -> Listing {
        Listing(
            id: .sample(id),
            owner: Samples.seller,
            categoryID: category,
            content: ListingContent(
                title: title,
                pricing: Listing.Pricing(amount: amount, currencyCode: "EUR"),
                attributes: attributes,
                locality: Listing.Locality(name: "Somewhere", regionCode: regionCode)
            ),
            state: state,
            postedDate: Samples.day(-3),
            modificationDate: Samples.day(-3),
            expirationDate: expirationDate
        )
    }

    /// The sample bicycle, a mountain bike, a flat, and two bicycles no search finds: one paused, one expired.
    static let shelf = [
        Samples.bicycle(),
        listing("bike-2", title: "Mountain bike, disc brakes", amount: 300,
                attributes: [Samples.frameSize: .number(52), colour: .choice(["red"])], regionCode: "region-8"),
        listing("flat-1", title: "Two-room flat by the river", in: homes.id, amount: 900, regionCode: "region-7"),
        listing("bike-3", title: "Road bicycle, paused", amount: 200, regionCode: "region-7", state: .paused),
        listing("bike-4", title: "Road bicycle, expired", amount: 250, regionCode: "region-7",
                expirationDate: Samples.day(-1))
    ]

    /// The identifiers of the listings `query` finds on the shelf, in order.
    static func found(_ query: ListingQuery) async throws -> [String] {
        try await service(listings: shelf).search(query, page: nil).listings.map(\.id.rawValue)
    }

    // MARK: Searching

    @Test("A search finds live listings by their folded words, and nothing else")
    func searchByText() async throws {
        #expect(try await Self.found(ListingQuery()) == ["bike-1", "bike-2", "flat-1"])
        #expect(try await Self.found(ListingQuery(text: "  ROAD ")) == ["bike-1"])
        #expect(try await Self.found(ListingQuery(text: "bike disc")) == ["bike-2"])
        #expect(try await Self.found(ListingQuery(text: "bike boat")) == [])
    }

    @Test("A search in a category finds the listings in it and in the categories under it")
    func searchByCategory() async throws {
        #expect(try await Self.found(ListingQuery(categoryID: Self.sports.id)) == ["bike-1", "bike-2"])
        #expect(try await Self.found(ListingQuery(categoryID: Self.homes.id)) == ["flat-1"])
    }

    @Test("A search finds listings whose attributes, price and region match")
    func searchByConstraintsPriceAndRegion() async throws {
        #expect(try await Self.found(ListingQuery(constraints: [Samples.frameSize: .between(.init(lower: 54))]))
                    == ["bike-1"])
        #expect(try await Self.found(ListingQuery(constraints: [Self.colour: .anyOf(["red", "blue"])])) == ["bike-2"])
        #expect(try await Self.found(ListingQuery(constraints: [Self.colour: .anyOf([])])).count == 3)
        #expect(try await Self.found(ListingQuery(price: .init(lower: 400, upper: 900))) == ["bike-1", "flat-1"])
        #expect(try await Self.found(ListingQuery(area: .region("region-7"))) == ["bike-1", "flat-1"])
    }

    @Test("Results come a page at a time, each pointing to the next, and a mark the service didn't give isn't found")
    func paging() async throws {
        let service = Self.service(listings: Self.shelf, pageSize: 2)
        let first = try await service.search(ListingQuery(), page: nil)
        #expect(first.listings.map(\.id.rawValue) == ["bike-1", "bike-2"])
        #expect(first.totalCount == 3)
        let second = try await service.search(ListingQuery(), page: first.nextPage)
        #expect(second.listings.map(\.id.rawValue) == ["flat-1"])
        #expect(second.nextPage == nil)
        await #expect(throws: ListingsError.notFound) {
            try await service.search(ListingQuery(), page: "page-of-another-service")
        }
        let own = try await service.ownListings(page: nil)
        #expect(own.listings.count == 2)
        #expect(own.totalCount == 5)
    }

    // MARK: Offers

    @Test("Offers go through the negotiation: made by the person, answered by the other side")
    func offersFollowTheNegotiation() async throws {
        let service = Self.service(account: Samples.buyer)
        let id = ListingOffer.ID()
        let bicycle = Samples.bicycle().id
        await #expect(throws: ListingsError.invalidAmount) {
            try await service.send(.make(id, listing: bicycle, amount: 0, currencyCode: "EUR"), key: ListingWrite.ID())
        }
        let made = try await service.send(
            .make(id, listing: bicycle, amount: 400, currencyCode: "EUR"), key: ListingWrite.ID()
        )
        #expect(made.state == .made)
        #expect(made.buyer == Samples.buyer)

        try await service.receive(.respond(id, .counter(430)), from: Samples.seller)
        await #expect(throws: ListingsError.notAllowed) {
            try await service.receive(.respond(id, .accept), from: Samples.seller)
        }
        let accepted = try await service.send(.respond(id, .accept), key: ListingWrite.ID())
        #expect(accepted.state == .accepted)
        #expect(accepted.latest.amount == 430)
        #expect(try await service.offers(page: nil).offers == [accepted])
    }

    // MARK: Saved searches

    @Test("A saved search is kept under its own identifier, marked viewed, and deleted")
    func savedSearches() async throws {
        let service = Self.service()
        let search = SavedSearch(name: "Road bicycles", query: ListingQuery(text: "road"), creationDate: Samples.now)
        #expect(try await service.save(search, key: ListingWrite.ID()) == search)
        #expect(try await service.savedSearches() == [search])

        let viewed = try await service.markViewed(search.id, at: Samples.hour(1), key: ListingWrite.ID())
        #expect(viewed.lastViewedDate == Samples.hour(1))
        #expect(viewed.newListingCount == 0)

        try await service.deleteSearch(search.id, key: ListingWrite.ID())
        #expect(try await service.savedSearches() == [])
        await #expect(throws: ListingsError.notFound) {
            try await service.deleteSearch(search.id, key: ListingWrite.ID())
        }
    }

    // MARK: Saved listings

    @Test("A listing saved is kept with when it was saved, saving it again keeps that date, and unsaving takes it out")
    func savedListings() async throws {
        let clock = ImmediateClock(startDate: Samples.now)
        let service = InMemoryListingService(account: Samples.buyer, listings: Self.shelf, now: { clock.date })
        let bicycle = Samples.bicycle().id
        let flat = Listing.ID.sample("flat-1")
        let key = ListingWrite.ID()
        try await service.setSaved(true, for: bicycle, key: key)
        clock.advance(by: .seconds(3_600))
        try await service.setSaved(true, for: flat, key: ListingWrite.ID())
        try await service.setSaved(true, for: bicycle, key: ListingWrite.ID())
        #expect(try await service.savedListings() == [
            SavedListing(listingID: bicycle, savedDate: Samples.now),
            SavedListing(listingID: flat, savedDate: Samples.hour(1))
        ])

        try await service.setSaved(false, for: bicycle, key: ListingWrite.ID())
        try await service.setSaved(false, for: bicycle, key: ListingWrite.ID())
        #expect(try await service.savedListings().map(\.listingID) == [flat])
        #expect(await service.requests.first == .setSaved(true, for: bicycle, key: key))
        #expect(await service.requests.map(\.kind) == [
            .setSaved, .setSaved, .setSaved, .savedListings, .setSaved, .setSaved, .savedListings
        ])
    }

    @Test("A saved listing that has gone stays saved until it's unsaved; one the service doesn't hold can't be saved")
    func savedListingThatHasGone() async throws {
        let gone = SavedListing(listingID: .sample("sold-and-gone"), savedDate: Samples.day(-2))
        let service = InMemoryListingService(
            account: Samples.buyer, listings: Self.shelf, savedListings: [gone], now: { Samples.now }
        )
        #expect(try await service.savedListings() == [gone])
        await #expect(throws: ListingsError.notFound) {
            try await service.setSaved(true, for: .sample("no-such-listing"), key: ListingWrite.ID())
        }
        try await service.setSaved(false, for: gone.listingID, key: ListingWrite.ID())
        #expect(try await service.savedListings().isEmpty)
    }

    // MARK: Options

    @Test("Options that load on demand are those whose condition holds for the values chosen")
    func loadedOptions() async throws {
        let make = ListingAttribute.Key.sample("make")
        let model = ListingAttribute.Key.sample("model")
        let schema = ListingSchema(attributes: [
            ListingAttribute(key: make, title: "Make", kind: .choice(.init(options: .listed([
                .init(id: "make-a", title: "Make A"), .init(id: "make-b", title: "Make B")
            ])))),
            ListingAttribute(key: model, title: "Model", kind: .choice(.init(options: .loaded(dependsOn: [make]))))
        ])
        var bicycles = Self.bicycles
        bicycles.schema = schema
        let racer = ListingAttribute.Option(id: "racer", title: "Racer", condition: .chosen(make, anyOf: ["make-a"]))
        let trail = ListingAttribute.Option(id: "trail", title: "Trail", condition: .chosen(make, anyOf: ["make-b"]))
        let service = InMemoryListingService(
            account: Samples.seller,
            categories: [Self.sports, bicycles],
            loadedOptions: [model: [racer, trail]],
            now: { Samples.now }
        )
        let options = try await service.options(for: model, in: bicycles.id, given: [make: .choice(["make-a"])])
        #expect(options == [racer])
        await #expect(throws: ListingsError.notFound) {
            try await service.options(for: model, in: Self.homes.id, given: [:])
        }
    }

    // MARK: Parts a backend may not have

    @Test(
        """
        A backend with only the required calls has no options, packages, offers, saved searches, saved listings or \
        allowances, and deletes no photos
        """
    )
    func optionalPartsAreUnsupported() async {
        let service: any ListingService = CatalogueOnly()
        let key = ListingWrite.ID()
        let search = SavedSearch(name: "Any", query: ListingQuery(), creationDate: Samples.now)
        await #expect(throws: ListingsError.unsupported) { try await service.packages() }
        await #expect(throws: ListingsError.unsupported) { try await service.allowances() }
        await #expect(throws: ListingsError.unsupported) { try await service.savedSearches() }
        await #expect(throws: ListingsError.unsupported) { try await service.offers(page: nil) }
        await #expect(throws: ListingsError.unsupported) {
            try await service.options(for: Samples.frameSize, in: Samples.bicycles, given: [:])
        }
        await #expect(throws: ListingsError.unsupported) {
            try await service.send(.respond(ListingOffer.ID(), .accept), key: key)
        }
        await #expect(throws: ListingsError.unsupported) { try await service.save(search, key: key) }
        await #expect(throws: ListingsError.unsupported) { try await service.deleteSearch(search.id, key: key) }
        await #expect(throws: ListingsError.unsupported) {
            try await service.markViewed(search.id, at: Samples.now, key: key)
        }
        await #expect(throws: ListingsError.unsupported) {
            try await service.report(ListingReport(listingID: Samples.bicycle().id, reasonID: "spam"), key: key)
        }
        await #expect(throws: ListingsError.unsupported) {
            try await service.redeem(PackageOrder(packageID: .sample("any"), key: key))
        }
        await #expect(throws: ListingsError.unsupported) { try await service.savedListings() }
        await #expect(throws: ListingsError.unsupported) {
            try await service.setSaved(true, for: Samples.bicycle().id, key: key)
        }
        await #expect(throws: ListingsError.unsupported) {
            try await service.deletePhoto(Listing.Photo(id: Listing.Photo.ID()), key: key)
        }
    }
}

/// A backend that answers only what every marketplace has: its catalogue and its listings.
private struct CatalogueOnly: ListingService {
    func categories() async throws(ListingsError) -> [ListingCategory] { [] }
    func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        ListingResults(listings: [])
    }
    func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing { throw .notFound }
    func ownListings(page: String?) async throws(ListingsError) -> ListingResults { ListingResults(listings: []) }
    func upload(_ photo: Listing.Photo.Upload, key: ListingWrite.ID) async throws(ListingsError) -> Listing.Photo {
        Listing.Photo(id: photo.id)
    }
    func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        throw .notAllowed
    }
    func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        throw .notAllowed
    }
    func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        throw .notAllowed
    }
    func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        throw .notAllowed
    }
}
