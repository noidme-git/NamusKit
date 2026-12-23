import Foundation
import NamusKitCore
import NamusKitListings
import Synchronization

/// A backend whose reads of the person's listings, once ``delayReads(_:)`` asks, are answered at once but reach the
/// centre only on ``deliver()``: a read that crossed a change on its way back. Every call goes to the in-memory
/// service it wraps.
actor LateReads: ListingService {
    let base: InMemoryListingService
    /// How many of the next reads of the person's listings land late.
    private var lateCount = 0
    /// The reads answered already that wait to land.
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ base: InMemoryListingService) {
        self.base = base
    }

    /// How many reads are answered and wait to land.
    var waitingCount: Int {
        waiting.count
    }

    /// Makes the next `count` reads of the person's listings land only on ``deliver()``.
    func delayReads(_ count: Int = 1) {
        lateCount += count
    }

    /// Lands the reads answered so far.
    func deliver() {
        let landing = waiting
        waiting = []
        for read in landing {
            read.resume()
        }
    }

    func ownListings(page: String?) async throws(ListingsError) -> ListingResults {
        let results = try await base.ownListings(page: page)
        guard lateCount > 0 else { return results }
        lateCount -= 1
        await withCheckedContinuation { waiting.append($0) }
        return results
    }

    func categories() async throws(ListingsError) -> [ListingCategory] {
        try await base.categories()
    }

    func options(
        for key: ListingAttribute.Key,
        in category: ListingCategory.ID,
        given chosen: [ListingAttribute.Key: AttributeValue]
    ) async throws(ListingsError) -> [ListingAttribute.Option] {
        try await base.options(for: key, in: category, given: chosen)
    }

    func packages() async throws(ListingsError) -> [ListingPackage] {
        try await base.packages()
    }

    func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        try await base.search(query, page: page)
    }

    func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        try await base.listing(id)
    }

    func offers(page: String?) async throws(ListingsError) -> ListingOffer.Results {
        try await base.offers(page: page)
    }

    func savedSearches() async throws(ListingsError) -> [SavedSearch] {
        try await base.savedSearches()
    }

    func savedListings() async throws(ListingsError) -> [SavedListing] {
        try await base.savedListings()
    }

    func allowances() async throws(ListingsError) -> [Allowance] {
        try await base.allowances()
    }

    func upload(_ photo: Listing.Photo.Upload, key: ListingWrite.ID) async throws(ListingsError) -> Listing.Photo {
        try await base.upload(photo, key: key)
    }

    func deletePhoto(_ photo: Listing.Photo, key: ListingWrite.ID) async throws(ListingsError) {
        try await base.deletePhoto(photo, key: key)
    }

    func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await base.create(in: category, content, key: key)
    }

    func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await base.update(id, in: category, to: content, baseRevision: baseRevision, key: key)
    }

    func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await base.apply(move, to: id, closing: closing, key: key)
    }

    func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await base.delete(id, key: key)
    }

    func send(_ step: ListingOffer.Step, key: ListingWrite.ID) async throws(ListingsError) -> ListingOffer {
        try await base.send(step, key: key)
    }

    func save(_ search: SavedSearch, key: ListingWrite.ID) async throws(ListingsError) -> SavedSearch {
        try await base.save(search, key: key)
    }

    func deleteSearch(_ id: SavedSearch.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await base.deleteSearch(id, key: key)
    }

    func markViewed(_ id: SavedSearch.ID, at date: Date, key: ListingWrite.ID) async throws(ListingsError)
        -> SavedSearch {
        try await base.markViewed(id, at: date, key: key)
    }

    func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await base.setSaved(isSaved, for: id, key: key)
    }

    func report(_ report: ListingReport, key: ListingWrite.ID) async throws(ListingsError) {
        try await base.report(report, key: key)
    }

    func redeem(_ order: PackageOrder) async throws(ListingsError) -> [Allowance] {
        try await base.redeem(order)
    }
}
