import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitModeration
import Testing

/// The in-memory service answers as a backend would: each key once, moves through the lifecycle, offers through the
/// negotiation, allowances used up, packages granted, and calls failed or held as a test scripts them.
@Suite(.timeLimit(.minutes(1)))
struct InMemoryListingServiceTests {
    static let sports = ListingCategory(id: .sample("sports"), title: "Sports")
    static let bicycles = ListingCategory(id: Samples.bicycles, parentID: sports.id, title: "Bicycles")
    static let homes = ListingCategory(id: .sample("homes"), title: "Homes")
    static let categories = [sports, bicycles, homes]

    /// What a new bicycle listing says.
    static let content = ListingContent(
        title: "Touring bicycle",
        pricing: Listing.Pricing(amount: 380, currencyCode: "EUR", isNegotiable: true),
        locality: Listing.Locality(name: "Riverside", regionCode: "region-7")
    )

    /// A service in euros for `account` holding the sample bicycle and `listings`, on a clock stopped at
    /// ``Samples/now``.
    static func service(
        account: PersonID = Samples.seller,
        listings: [Listing] = [Samples.bicycle()],
        allowances: [Allowance] = [],
        packages: [ListingPackage] = [],
        reviewsNewListings: Bool = false,
        pageSize: Int = 20
    ) -> InMemoryListingService {
        InMemoryListingService(
            account: account,
            categories: categories,
            currencyCode: "EUR",
            listings: listings,
            allowances: allowances,
            packages: packages,
            reviewsNewListings: reviewsNewListings,
            pageSize: pageSize,
            now: { Samples.now }
        )
    }

    // MARK: Keys

    @Test("A change sent twice under one key happens once, and both calls get the first answer")
    func sameKeyOnce() async throws {
        let service = Self.service()
        let key = ListingWrite.ID()
        let first = try await service.create(in: Samples.bicycles, Self.content, key: key)
        let second = try await service.create(in: Samples.bicycles, Self.content, key: key)
        #expect(second == first)
        #expect(await service.listings.count == 2)
        #expect(await service.requests == [
            .create(in: Samples.bicycles, key: key), .create(in: Samples.bicycles, key: key)
        ])
    }

    @Test("A key used again for another change is a conflict")
    func keyReusedForAnotherChange() async throws {
        let service = Self.service()
        let key = ListingWrite.ID()
        let listing = try await service.create(in: Samples.bicycles, Self.content, key: key)
        await #expect(throws: ListingsError.conflict) {
            try await service.delete(listing.id, key: key)
        }
        #expect(await service.listings.contains { $0.id == listing.id })
    }

    // MARK: Listings

    @Test("A new listing goes live at once, owned by the person, posted now, with a revision")
    func createGoesLive() async throws {
        let listing = try await Self.service().create(in: Samples.bicycles, Self.content, key: ListingWrite.ID())
        #expect(listing.state == .live)
        #expect(listing.owner == Samples.seller)
        #expect(listing.categoryID == Samples.bicycles)
        #expect(listing.content == Self.content)
        #expect(listing.postedDate == Samples.now)
        #expect(listing.modificationDate == Samples.now)
        #expect(listing.revision != nil)
    }

    @Test("A marketplace that reviews new listings holds one in review until a moderator decides")
    func scriptedDecision() async throws {
        let service = Self.service(reviewsNewListings: true)
        let created = try await service.create(in: Samples.bicycles, Self.content, key: ListingWrite.ID())
        #expect(created.state == .inReview)
        #expect(created.postedDate == nil)

        let approval = ListingModeration(decision: ModerationDecision(outcome: .approved, decisionDate: Samples.now))
        try await service.decide(approval, for: created.id)
        let approved = try await service.listing(created.id)
        #expect(approved.state == .live)
        #expect(approved.moderation == approval)
        #expect(approved.postedDate == Samples.now)

        await #expect(throws: ListingsError.notAllowed) {
            let rejection = ModerationDecision(outcome: .rejected, decisionDate: Samples.now)
            try await service.decide(ListingModeration(decision: rejection), for: created.id)
        }
        await #expect(throws: ListingsError.notFound) {
            try await service.decide(approval, for: .sample("no-such-listing"))
        }
    }

    @Test("The owner's moves follow the lifecycle; one it doesn't allow, or on someone else's listing, is refused")
    func moves() async throws {
        let service = Self.service()
        let bicycle = Samples.bicycle().id
        await #expect(throws: ListingsError.notAllowed) {
            try await service.apply(.resume, to: bicycle, closing: nil, key: ListingWrite.ID())
        }
        let paused = try await service.apply(.pause, to: bicycle, closing: nil, key: ListingWrite.ID())
        #expect(paused.state == .paused)

        let closing = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.now)
        let closed = try await service.apply(.close, to: bicycle, closing: closing, key: ListingWrite.ID())
        #expect(closed.state == .closed)
        #expect(closed.closing == closing)

        let asBuyer = Self.service(account: Samples.buyer)
        await #expect(throws: ListingsError.notAllowed) {
            try await asBuyer.apply(.pause, to: bicycle, closing: nil, key: ListingWrite.ID())
        }
        await #expect(throws: ListingsError.notAllowed) {
            try await asBuyer.delete(bicycle, key: ListingWrite.ID())
        }
    }

    @Test("An edit against the listing's revision is taken, and one against an older revision is a conflict")
    func revisions() async throws {
        let service = Self.service()
        let created = try await service.create(in: Samples.bicycles, Self.content, key: ListingWrite.ID())
        var content = Self.content
        content.title = "Touring bicycle with racks"
        let edited = try await service.update(
            created.id, in: Samples.bicycles, to: content, baseRevision: created.revision, key: ListingWrite.ID()
        )
        #expect(edited.content.title == "Touring bicycle with racks")
        #expect(edited.revision != created.revision)
        await #expect(throws: ListingsError.conflict) {
            try await service.update(
                created.id, in: Samples.bicycles, to: content, baseRevision: created.revision, key: ListingWrite.ID()
            )
        }
        let unchecked = try await service.update(
            created.id, in: Samples.bicycles, to: Self.content, baseRevision: nil, key: ListingWrite.ID()
        )
        #expect(unchecked.content == Self.content)
    }

    @Test("A deleted listing is gone")
    func delete() async throws {
        let service = Self.service()
        try await service.delete(Samples.bicycle().id, key: ListingWrite.ID())
        #expect(await service.listings.isEmpty)
        await #expect(throws: ListingsError.notFound) {
            try await service.listing(Samples.bicycle().id)
        }
    }

    // MARK: Photos

    @Test("A photo removed after its upload is deleted once, and one the service doesn't keep isn't found")
    func deletePhoto() async throws {
        let service = Self.service()
        let upload = Listing.Photo.Upload(
            id: Listing.Photo.ID(), data: Data([0xFF, 0xD8, 0xFF]), contentType: "image/jpeg"
        )
        let photo = try await service.upload(upload, key: ListingWrite.ID())
        let key = ListingWrite.ID()
        try await service.deletePhoto(photo, key: key)
        try await service.deletePhoto(photo, key: key)
        await #expect(throws: ListingsError.notFound) {
            try await service.deletePhoto(photo, key: ListingWrite.ID())
        }
        await #expect(throws: ListingsError.notFound) {
            try await service.deletePhoto(Listing.Photo(id: Listing.Photo.ID()), key: ListingWrite.ID())
        }
        #expect(await service.requests[1...2] == [.deletePhoto(photo.id, key: key), .deletePhoto(photo.id, key: key)])
    }

    // MARK: Scripting

    @Test("A call fails as set for its kind, other kinds still work, and it works again once the error is cleared")
    func errorsPerKind() async throws {
        let service = Self.service()
        await service.setError(.serverUnavailable, for: .search)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await service.search(ListingQuery(), page: nil)
        }
        #expect(try await service.listing(Samples.bicycle().id) == Samples.bicycle())
        await service.setError(nil, for: .search)
        #expect(try await service.search(ListingQuery(), page: nil).listings == [Samples.bicycle()])
        #expect(await service.requests.map(\.kind) == [.search, .listing, .search])
    }

    @Test("A held call is recorded when it's made, and answers once released")
    func holdAndRelease() async throws {
        let service = Self.service()
        await service.hold(.create)
        let creating = Task {
            try await service.create(in: Samples.bicycles, Self.content, key: ListingWrite.ID())
        }
        #expect(await eventually { await service.requests.count == 1 })
        #expect(await service.listings.count == 1)

        await service.release(.create)
        let created = try await creating.value
        #expect(await service.listings.last == created)
        // Released, the kind answers at once again.
        _ = try await service.create(in: Samples.bicycles, Self.content, key: ListingWrite.ID())
    }

    @Test("A held call whose task is cancelled ends as the network being unavailable")
    func heldCallCancelled() async {
        let service = Self.service()
        await service.hold(.search)
        let searching = Task {
            try await service.search(ListingQuery(), page: nil)
        }
        #expect(await eventually { await service.requests.count == 1 })
        searching.cancel()
        await #expect(throws: ListingsError.networkUnavailable) {
            try await searching.value
        }
    }

    // MARK: Allowances and packages

    @Test("Creating uses an allowance, and with none left it's refused as an allowance needed")
    func createUsesAllowances() async throws {
        let oneFree = Allowance(id: .sample("free-listings"), purpose: .listings, granted: 1, source: .free)
        let service = Self.service(allowances: [oneFree])
        _ = try await service.create(in: Samples.bicycles, Self.content, key: ListingWrite.ID())
        #expect(try await service.allowances().first?.used == 1)
        await #expect(throws: ListingsError.allowanceNeeded(.listings)) {
            try await service.create(in: Samples.bicycles, Self.content, key: ListingWrite.ID())
        }
        #expect(await service.listings.count == 2)
    }

    @Test("A placement bought for one listing is paid, so the listing shows as sponsored until it ends")
    func boughtPlacementIsSponsored() async throws {
        let top = Listing.Placement.Kind.sample("top")
        let week = ListingPackage(
            id: .sample("top-for-a-week"), title: "Top for a week",
            grants: [.placement(top, duration: .seconds(7 * 86_400), count: 1)],
            price: 4, currencyCode: "EUR", appliesToOneListing: true
        )
        var free = week
        free.id = .sample("free-top")
        free.price = 0
        let service = Self.service(packages: [week, free])
        let bicycle = Samples.bicycle().id

        _ = try await service.redeem(PackageOrder(packageID: free.id, listingID: bicycle, key: ListingWrite.ID()))
        #expect(try await service.listing(bicycle).isSponsored(at: Samples.now) == false)

        _ = try await service.redeem(PackageOrder(packageID: week.id, listingID: bicycle, key: ListingWrite.ID()))
        let lifted = try await service.listing(bicycle)
        #expect(lifted.isSponsored(at: Samples.now))
        #expect(lifted.isSponsored(at: Samples.day(7)) == false)
        #expect(lifted.placements.map(\.kind) == [top, top])

        await #expect(throws: ListingsError.notAllowed) {
            try await service.redeem(PackageOrder(packageID: week.id, key: ListingWrite.ID()))
        }
    }

    @Test("A package for many listings grants allowances from the day it's redeemed, once for its key")
    func packageGrantsAllowances() async throws {
        let bundle = ListingPackage(
            id: .sample("ten-listings"), title: "Ten listings", grants: [.listings(count: 10)],
            scope: .init(categoryIDs: [Self.sports.id]), validity: .seconds(30 * 86_400), price: 9, currencyCode: "EUR"
        )
        let service = Self.service(packages: [bundle])
        let order = PackageOrder(packageID: bundle.id, paymentProof: "signed-transaction", key: ListingWrite.ID())
        let granted = try await service.redeem(order)
        #expect(granted.count == 1)
        let allowance = try #require(granted.first)
        #expect(allowance.purpose == .listings)
        #expect(allowance.granted == 10)
        #expect(allowance.scope == bundle.scope)
        #expect(allowance.source == .package(bundle.id))
        #expect(allowance.endDate == Samples.day(30))
        #expect(try await service.redeem(order) == granted)
        await #expect(throws: ListingsError.notFound) {
            try await service.redeem(PackageOrder(packageID: .sample("no-such-package"), key: ListingWrite.ID()))
        }
    }
}
