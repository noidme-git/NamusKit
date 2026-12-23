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

/// A store in memory whose first listing of one directory waits until ``open()``, as a slow disk keeps its caller
/// waiting, so a test can act while a caller waits on the store. The wait ends by itself after 30 seconds, so a test
/// that fails first can't hold it for ever.
///
/// The store's calls are synchronous, as a disk's are, so the wait holds the caller's thread: use it for one caller
/// at a time.
final class GatedFileStore: FileStore {
    private struct Gate {
        var isArmed = true
        var isHolding = false
    }

    private let base = InMemoryFileStore()
    private let directory: String
    private let gate = Mutex(Gate())
    private let opening = DispatchSemaphore(value: 0)

    /// A store whose first listing of `directory` waits until ``open()``.
    init(holding directory: String) {
        self.directory = directory
    }

    /// Whether a caller waits on the listing now.
    var isHolding: Bool {
        gate.withLock { $0.isHolding }
    }

    /// Lets the caller waiting on the listing go on.
    func open() {
        opening.signal()
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        let holds = gate.withLock { gate in
            guard gate.isArmed, path == directory else { return false }
            gate.isArmed = false
            gate.isHolding = true
            return true
        }
        if holds {
            _ = opening.wait(timeout: .now() + .seconds(30))
            gate.withLock { $0.isHolding = false }
        }
        return try base.contentsOfDirectory(at: path)
    }

    func load(_ path: String) throws -> Data? {
        try base.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        try base.save(data, to: path)
    }

    func remove(_ path: String) throws {
        try base.remove(path)
    }

    func removeAll() throws {
        try base.removeAll()
    }
}
