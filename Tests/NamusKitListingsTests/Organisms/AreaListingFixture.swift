import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitPlaces

/// An ``AreaListingService`` for the seller, over listings kept in memory as area posts, with a journal in memory and
/// a clock the test moves: the fixture the area suites share.
///
/// Its marketplace sells in euros, in a catalogue of vehicles with cars under them, and of bicycles, every category a
/// slug, with the standard price bands.
struct AreaListingFixture {
    /// Vehicles, the top of cars.
    static let vehicles = ListingCategory(id: .sample("vehicles"), title: "Vehicles")
    /// Cars, under vehicles.
    static let cars = ListingCategory(id: .sample("cars"), parentID: vehicles.id, title: "Cars")
    /// Bicycles, a top category.
    static let bicycles = ListingCategory(id: .sample("bicycles"), title: "Bicycles")
    /// The marketplace's catalogue.
    static let tree: CategoryTree = {
        guard let tree = try? CategoryTree([vehicles, cars, bicycles]) else {
            preconditionFailure("The sample catalogue is a valid tree.")
        }
        return tree
    }()

    /// The indexing in euros, with the standard bands.
    static let indexing = ListingIndexing(currencyCode: "EUR")
    /// The centre of the samples' town, and where the seller's listings are.
    static let town = Coordinate.sample(latitude: 12.9716, longitude: 77.5946)

    let clock = ManualClock(startDate: Samples.now)
    let area: InMemoryAreaPostService<Listing>
    let store = InMemoryFileStore()
    let service: AreaListingService

    /// A fixture whose area holds `posts` and pages `pageSize` posts at a time.
    init(
        posts: [AreaPost<Listing>] = [],
        pageSize: Int = 100,
        policy: AreaListingService.Policy = .standard,
        listingsCarryRegionCodes: Bool = true,
        hiding: @escaping @Sendable (Listing) -> Bool = { _ in false },
        moderation: (@Sendable (Set<Listing.ID>) async -> [Listing.ID: ModerationDecision])? = nil,
        savedListings: (any SavedListingsSync)? = nil,
        log: Log = .disabled
    ) {
        let clock = clock
        area = InMemoryAreaPostService(author: Samples.seller, posts: posts, pageSize: pageSize) { clock.date }
        service = AreaListingService(
            owner: Samples.seller,
            area: area,
            categories: Self.tree,
            indexing: Self.indexing,
            store: store,
            listingsCarryRegionCodes: listingsCarryRegionCodes,
            hiding: hiding,
            moderation: moderation,
            savedListings: savedListings,
            policy: policy,
            now: { clock.date },
            log: log
        )
    }

    /// A second service for the seller on the same area and the same journal, as after a relaunch.
    func relaunched() -> AreaListingService {
        let clock = clock
        return AreaListingService(
            owner: Samples.seller,
            area: area,
            categories: Self.tree,
            indexing: Self.indexing,
            store: store,
            now: { clock.date }
        )
    }

    /// Bicycle content priced at `price` euros, at `coordinate`.
    static func content(
        title: String = "Road bicycle",
        price: Decimal? = 450,
        at coordinate: Coordinate = town
    ) -> ListingContent {
        ListingContent(
            title: title,
            details: "Serviced last spring.",
            pricing: price.map { Listing.Pricing(amount: $0, currencyCode: "EUR") },
            locality: Listing.Locality(name: "Riverside", coordinate: coordinate)
        )
    }

    /// Someone's post of a listing numbered `number`, in `category`, priced at `price` euros, at `coordinate`, made
    /// `minutesAgo` minutes before the samples' moment, and filed and indexed as the service files its own.
    static func post(
        _ number: Int,
        in category: ListingCategory = bicycles,
        title: String = "Road bicycle",
        price: Decimal? = 450,
        at coordinate: Coordinate = town,
        minutesAgo: Int? = nil,
        by author: PersonID = Samples.stranger
    ) -> AreaPost<Listing> {
        let date = Samples.now.addingTimeInterval(-60 * Double(minutesAgo ?? number))
        let content = content(title: title, price: price, at: coordinate)
        let listing = Listing(
            id: .sample("key-\(number)"),
            owner: author,
            categoryID: category.id,
            content: content,
            state: .live,
            postedDate: date,
            modificationDate: date
        )
        return AreaPost(
            id: .sample("other-post-\(number)"),
            author: author,
            address: .sample("other-address-\(number)"),
            scope: AreaScope(coordinate, lengths: 3...6),
            topics: Set(indexing.topics(for: category.id, in: tree) ?? []),
            labels: Set(indexing.labels(for: content.pricing)),
            creationDate: date,
            expirationDate: Samples.day(30),
            body: listing
        )
    }
}

/// A person's saved listings kept in memory, as a sync across their devices keeps them: each change applied once for
/// its key, a save dated by the clock it's given, the latest saved first.
actor SavedListingsInMemory: SavedListingsSync {
    /// The saved listings, the latest saved first.
    private(set) var saved: [SavedListing] = []
    /// The keys of the changes applied.
    private var appliedKeys: Set<ListingWrite.ID> = []
    /// What every call fails with from now on; nil when they work.
    private var error: ListingsError?
    /// The date a save is dated by.
    private let now: @Sendable () -> Date

    /// Saved listings dated by `now`.
    init(now: @escaping @Sendable () -> Date) {
        self.now = now
    }

    /// Makes every call fail with `error` from now on, or work again when it's nil.
    func setError(_ error: ListingsError?) {
        self.error = error
    }

    func savedListings() throws(ListingsError) -> [SavedListing] {
        if let error { throw error }
        return saved
    }

    func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) throws(ListingsError) {
        if let error { throw error }
        guard appliedKeys.insert(key).inserted else { return }
        let isSavedNow = saved.contains { $0.listingID == id }
        if isSaved, !isSavedNow {
            saved.insert(SavedListing(listingID: id, savedDate: now()), at: 0)
        } else if !isSaved {
            saved.removeAll { $0.listingID == id }
        }
    }
}

/// An area that answers the pages it's given, the first without a cursor and each next one after the cursor of
/// the one before, as an adapter does that leaves out every post of a page it can't read but keeps where the next
/// page starts. It serves nothing else and takes no writes.
struct ScriptedPagesArea: AreaPostService {
    let pages: [AreaPost<Listing>.Page]

    func page(
        in cover: AreaCover,
        matching query: AreaPostQuery,
        after cursor: AreaPost<Listing>.Page.Cursor?
    ) async throws(AreaPostError) -> AreaPost<Listing>.Page {
        guard let cursor else { return pages[0] }
        guard let index = pages.firstIndex(where: { $0.next == cursor }), pages.indices.contains(index + 1) else {
            throw .malformed
        }
        return pages[index + 1]
    }

    func updates(
        in cover: AreaCover,
        matching query: AreaPostQuery
    ) async throws(AreaPostError) -> AsyncStream<AreaPost<Listing>.Update> {
        throw .unsupported
    }

    func posts(_ targets: Set<AreaPost<Listing>.Target>) async throws(AreaPostError) -> [AreaPost<Listing>] {
        []
    }

    func publish(
        _ draft: AreaPost<Listing>.Draft,
        key: AreaPost<Listing>.WriteKey
    ) async throws(AreaPostError) -> AreaPost<Listing>.Publication {
        throw .unsupported
    }

    func withdraw(
        _ targets: Set<AreaPost<Listing>.Target>,
        key: AreaPost<Listing>.WriteKey
    ) async throws(AreaPostError) {
        throw .unsupported
    }
}

extension Coordinate {
    /// The coordinate at `latitude` and `longitude`, for samples known to be in range.
    static func sample(latitude: Double, longitude: Double) -> Coordinate {
        guard let coordinate = Coordinate(latitude: latitude, longitude: longitude) else {
            preconditionFailure("The sample coordinate is in range.")
        }
        return coordinate
    }

    /// The coordinate `meters` metres north of this one.
    func north(_ meters: Double) -> Coordinate {
        .sample(latitude: latitude + meters / 111_195, longitude: longitude)
    }
}
