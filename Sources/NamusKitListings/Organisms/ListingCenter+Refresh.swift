import Foundation
import NamusKitCore

// Reading from the backend: refreshing the snapshot's parts, a listing, and searches.
extension ListingCenter {
    /// Reads `parts` of the snapshot again from the backend, all at once, and keeps each one that comes back. A part
    /// that fails keeps the copy the centre holds; one the backend doesn't have is empty, with no error, except the
    /// saved searches and listings, which the device then keeps alone.
    ///
    /// The person's own listings and offers are read page by page, up to the policy's
    /// ``Policy/cachedListingLimit``.
    ///
    /// - Parameter parts: The parts to read; every part by default.
    /// - Returns: The error of each part that failed; empty when all came back.
    @discardableResult
    public func refresh(
        _ parts: Set<ListingsSnapshot.Part> = Set(ListingsSnapshot.Part.allCases)
    ) async -> [ListingsSnapshot.Part: ListingsError] {
        let service = service
        let limit = policy.cachedListingLimit
        let wipes = wipeCount
        let results = await withTaskGroup(of: (ListingsSnapshot.Part, Result<Fetched, ListingsError>).self) { group in
            for part in parts {
                group.addTask { (part, await Fetched.read(part, from: service, limit: limit)) }
            }
            var results: [ListingsSnapshot.Part: Result<Fetched, ListingsError>] = [:]
            for await (part, result) in group {
                results[part] = result
            }
            return results
        }
        guard wipeCount == wipes else {
            log.debug("Dropped a refresh begun before a data wipe")
            return [:]
        }
        let date = now()
        var errors: [ListingsSnapshot.Part: ListingsError] = [:]
        for part in ListingsSnapshot.Part.allCases {
            switch results[part] {
            case .success(let fetched)?:
                keep(fetched, refreshedAt: date)
                log.info("Refreshed the \(public: part.rawValue): \(fetched.count) items")
            case .failure(.unsupported)?:
                if let empty = Fetched.none(part) {
                    keep(empty, refreshedAt: date)
                    log.debug("The backend has no \(public: part.rawValue): it's empty")
                } else {
                    log.debug("The backend keeps no \(public: part.rawValue): the device's stay")
                }
            case .failure(let error)?:
                errors[part] = error
                log.warning("Couldn't refresh the \(public: part.rawValue), so the copy held stays: \(error)")
            case nil:
                break
            }
        }
        publish()
        return errors
    }

    /// The listing with the identifier `id`, as the backend holds it now, kept among the person's own listings or
    /// those they looked at lately. When it can't be read, the copy the snapshot holds stays; a saved listing the
    /// backend no longer has shows as unavailable (``ListingsSnapshot/isAvailable(_:at:lifecycle:)``) until it's
    /// unsaved.
    ///
    /// - Throws: The backend's error, such as ``ListingsError/notFound`` when there's no such listing.
    public func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        let wipes = wipeCount
        let listing: Listing
        do throws(ListingsError) {
            listing = try await service.listing(id)
        } catch {
            if error == .notFound, wipeCount == wipes {
                noteMissing(id)
            }
            throw error
        }
        guard wipeCount == wipes else {
            log.debug("Kept nothing of a listing read begun before a data wipe")
            return listing
        }
        noteFound(id)
        if listing.owner == account {
            keepOwn(listing)
        } else {
            current.viewedListings.removeAll { $0.id == id }
            current.viewedListings.insert(listing, at: 0)
            current.viewedListings = Array(current.viewedListings.prefix(policy.cachedListingLimit))
            saveViewedListings()
        }
        publish()
        return listing
    }

    /// A page of the live listings that match `query`, as the backend finds them now; not kept.
    ///
    /// - Parameters:
    ///   - query: What the person searches for.
    ///   - page: The mark of the page to read, from the last page's ``ListingResults/nextPage``; nil for the first.
    public func search(_ query: ListingQuery, page: String? = nil) async throws(ListingsError) -> ListingResults {
        try await service.search(query, page: page)
    }

    // MARK: Helpers

    /// Keeps a part read from the backend, dated `date`, and writes a warning for each of the person's listings whose
    /// state moved in a way the lifecycle doesn't list.
    private func keep(_ fetched: Fetched, refreshedAt date: Date) {
        switch fetched {
        case .categories(let tree):
            current.categories = tree
        case .packages(let packages):
            current.packages = packages
        case .ownListings(let listings):
            warnOfUnlistedMoves(from: current.ownListings, to: listings, at: date)
            current.ownListings = listings
        case .offers(let offers):
            current.offers = offers
        case .savedSearches(let searches):
            current.savedSearches = searches
        case .allowances(let allowances):
            current.allowances = allowances
        case .savedListings(let saved):
            keepConfirmed(saved)
        }
        current.refreshDates[fetched.part] = date
        save(fetched.part)
    }

    /// Writes a warning for each listing in `new` whose state differs from its copy in `old` by no move of the
    /// lifecycle: the backend's word stands, and the lifecycle may need the move.
    private func warnOfUnlistedMoves(from old: [Listing], to new: [Listing], at date: Date) {
        let lifecycle = policy.lifecycle
        for listing in new {
            guard let kept = old.first(where: { $0.id == listing.id }) else { continue }
            let before = kept.state(at: date, lifecycle: lifecycle)
            guard before != listing.state else { continue }
            let isListed = Listing.Move.allCases.contains { move in
                lifecycle.states(after: move, from: before).contains(listing.state)
            }
            if !isListed {
                log.warning("""
                    The listing \(redacted: listing.id) went from \(public: before.rawValue) to \
                    \(public: listing.state.rawValue), a move the lifecycle doesn't list
                    """)
            }
        }
    }
}

/// A part of the snapshot as the backend gave it.
enum Fetched: Sendable {
    case categories(CategoryTree)
    case packages([ListingPackage])
    case ownListings([Listing])
    case offers([ListingOffer])
    case savedSearches([SavedSearch])
    case allowances([Allowance])
    case savedListings([SavedListing])

    /// The part it is.
    var part: ListingsSnapshot.Part {
        switch self {
        case .categories: .categories
        case .packages: .packages
        case .ownListings: .ownListings
        case .offers: .offers
        case .savedSearches: .savedSearches
        case .allowances: .allowances
        case .savedListings: .savedListings
        }
    }

    /// How many items it holds, for the log.
    var count: Int {
        switch self {
        case .categories(let tree): tree.categories.count
        case .packages(let packages): packages.count
        case .ownListings(let listings): listings.count
        case .offers(let offers): offers.count
        case .savedSearches(let searches): searches.count
        case .allowances(let allowances): allowances.count
        case .savedListings(let saved): saved.count
        }
    }

    /// The part empty, as for a backend that doesn't have it; nil for the saved searches and listings, which the
    /// device keeps alone when the backend keeps none.
    static func none(_ part: ListingsSnapshot.Part) -> Fetched? {
        switch part {
        case .categories: (try? CategoryTree([])).map(Fetched.categories)
        case .packages: .packages([])
        case .ownListings: .ownListings([])
        case .offers: .offers([])
        case .savedSearches, .savedListings: nil
        case .allowances: .allowances([])
        }
    }

    /// Reads `part` from `service`, page by page up to `limit` items for the parts that have pages.
    static func read(_ part: ListingsSnapshot.Part, from service: any ListingService, limit: Int) async
        -> Result<Fetched, ListingsError> {
        do throws(ListingsError) {
            switch part {
            case .categories:
                return .success(.categories(try CategoryTree(try await service.categories())))
            case .packages:
                return .success(.packages(try await service.packages()))
            case .ownListings:
                let listings = try await pages(upTo: limit) { (page: String?) async throws(ListingsError) in
                    let results = try await service.ownListings(page: page)
                    return (results.listings, results.nextPage)
                }
                return .success(.ownListings(listings))
            case .offers:
                let offers = try await pages(upTo: limit) { (page: String?) async throws(ListingsError) in
                    let results = try await service.offers(page: page)
                    return (results.offers, results.nextPage)
                }
                return .success(.offers(offers))
            case .savedSearches:
                return .success(.savedSearches(try await service.savedSearches()))
            case .allowances:
                return .success(.allowances(try await service.allowances()))
            case .savedListings:
                return .success(.savedListings(try await service.savedListings()))
            }
        } catch {
            return .failure(error)
        }
    }

    /// The items of every page `read` gives, from the first, until there's no next page, a page comes back empty, or
    /// `limit` items are read.
    private static func pages<Item>(
        upTo limit: Int,
        _ read: (String?) async throws(ListingsError) -> ([Item], String?)
    ) async throws(ListingsError) -> [Item] {
        var items: [Item] = []
        var page: String?
        repeat {
            let (pageItems, next) = try await read(page)
            items += pageItems
            page = pageItems.isEmpty ? nil : next
        } while page != nil && items.count < limit
        return Array(items.prefix(limit))
    }
}
