import Foundation
import NamusKitCore
import NamusKitPlaces

// Reading: searches, one listing, and the person's own.
extension AreaListingService {
    /// A page of the live listings that match `query`: read from the area page after page, the area as its cells,
    /// the category as its one topic and the price as the bands it reaches, until the posts read hold
    /// ``Policy/pageSize`` matches or number ``Policy/scanLimit``, or the area gives an empty page, then checked on
    /// the device; with no total count, and with where to go on while the area has more.
    ///
    /// The newest come first, as the area gives them, for ``ListingQuery/Sort/newest`` and for
    /// ``ListingQuery/Sort/relevance``, which the area doesn't rank; the prices and the distance from a search's point
    /// order the page read. A listing the person may not see (``ListingVisibility``) is never among them, nor counts
    /// towards the page; one the visibility warns about comes with its ``Listing/warning``.
    ///
    /// - Throws: ``ListingsError/malformed`` for a page mark the area didn't give; ``ListingsError/unsupported`` for a
    ///   region with no cells listings are filed in when the area's listings keep no region code, before reading
    ///   anything; and as the area answers.
    public func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        var cursor = try Self.cursor(page)
        let (cover, check) = try reading(query)
        let narrowing = indexing.narrowing(of: query)
        var read = AreaFeedState<Listing>(policy: AreaFeedState.Policy(capacity: nil))
        var scanned = 0
        var matches: [Listing] = []
        var hiddenCount = 0
        repeat {
            let areaPage = try await asking("read a page") { () async throws(AreaPostError) in
                try await area.page(in: cover, matching: narrowing, after: cursor)
            }
            cursor = areaPage.next
            // An empty page ends this search with where to go on, so the next one does, and empty pages never loop.
            guard !areaPage.posts.isEmpty else { break }
            let date = now()
            for post in areaPage.posts {
                _ = read.apply(.post(post), at: date)
            }
            scanned += areaPage.posts.count
            let found = read.posts.compactMap(listing(from:)).filter { listing in
                listing.state(at: date) == .live && check.matches(
                    listing,
                    in: tree,
                    currencyCode: indexing.currencyCode,
                    locale: nil,
                    areaTolerance: policy.areaTolerance
                )
            }
            matches = await visible(found)
            hiddenCount = found.count - matches.count
        } while cursor != nil && matches.count < policy.pageSize && scanned < policy.scanLimit
        let rest = cursor == nil ? "none left" : "more to read"
        log.debug("Searched \(scanned) posts: \(matches.count) matches, \(hiddenCount) hidden, \(public: rest)")
        return ListingResults(listings: sorted(matches, by: query), nextPage: cursor?.rawValue)
    }

    /// The listing at the address `id`, as the area serves it now, with the marketplace's decision on it. Another
    /// person's comes as the ``ListingVisibility`` shows it, with the warning it puts before it; the person's own comes
    /// as it is, as among their own listings, even one the visibility hides, such as one the operator removed.
    ///
    /// - Throws: ``ListingsError/notFound`` when the area serves none there, or it's another person's that the person
    ///   may not see, and as the area answers.
    public func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        let posts = try await asking("read a listing") { () async throws(AreaPostError) in
            try await area.posts([.address(Self.address(of: id))])
        }
        guard let listing = posts.lazy.compactMap(listing(from:)).first(where: { $0.id == id }) else {
            throw .notFound
        }
        let shown = listing.owner == owner ? listing : await visible([listing]).first
        guard let shown else {
            log.debug("Left out the listing \(redacted: id): the person may not see it")
            throw .notFound
        }
        return await moderated([shown])[0]
    }

    /// A page of the person's own listings, wherever they're filed, the newest change first, with the marketplace's
    /// decisions on them: those the area serves, as this device last published them, and on the first page those the
    /// journal keeps that the area doesn't serve: in review, paused, closed without a deal, sold once its post has
    /// expired, and expired. The ``ListingVisibility`` hides none of them from their owner, here or read one by one.
    ///
    /// - Throws: ``ListingsError/malformed`` for a page mark the area didn't give, and as the area answers.
    public func ownListings(page: String?) async throws(ListingsError) -> ListingResults {
        let cursor = try Self.cursor(page)
        let areaPage = try await asking("read a page") { () async throws(AreaPostError) in
            try await area.page(in: .everywhere, matching: AreaPostQuery(authors: [owner]), after: cursor)
        }
        let date = now()
        let entries = Dictionary(keptEntries().map { ($0.listing.id, $0) }) { first, _ in first }
        var listings = areaPage.posts.filter { $0.author == owner }.compactMap(listing(from:)).map { served in
            reconciled(served, with: entries[served.id])
        }
        var unserved: [Listing] = []
        if cursor == nil {
            unserved = try await notServed(entries.values.filter { !$0.isServed(at: date) }, besides: listings)
            listings += unserved.map { listing in
                var listing = listing
                listing.state = listing.state(at: date)
                return listing
            }
        }
        listings = await moderated(listings).sorted { $0.modificationDate > $1.modificationDate }
        log.debug("Read \(listings.count) own listings, \(unserved.count) of them from the journal")
        return ListingResults(listings: listings, nextPage: areaPage.next?.rawValue)
    }

    // MARK: Helpers

    /// The area's cursor that a page mark holds; nil for the first page.
    ///
    /// - Throws: ``ListingsError/malformed`` for text no cursor holds.
    static func cursor(_ page: String?) throws(ListingsError) -> AreaPost<Listing>.Page.Cursor? {
        guard let page else { return nil }
        guard let cursor = AreaPost<Listing>.Page.Cursor(rawValue: page) else { throw .malformed }
        return cursor
    }

    /// The cells a search reads, as the indexing gives them (``ListingIndexing/cover(of:budget:snappingTo:regions:)``),
    /// and the query the device checks what they hold against: the cells covering the circle around a point, whose
    /// listings the device checks by distance; a region's own cells, which are the region, so its listings need no
    /// region code; or everywhere, for a region with no cells listings are filed in, whose code the device checks, or
    /// no area at all.
    ///
    /// - Throws: ``ListingsError/unsupported`` for a region with no cells listings are filed in when the area's
    ///   listings keep no region code, so the device couldn't check one.
    private func reading(_ query: ListingQuery) throws(ListingsError) -> (cover: AreaCover, check: ListingQuery) {
        let cover = indexing.cover(of: query, budget: policy.cellBudget, regions: regions)
        var check = query
        if case .region = query.area {
            if !cover.isEverywhere {
                check.area = nil
            } else if !listingsCarryRegionCodes {
                log.notice("Can't search a region with no cells: the area's listings keep no region code")
                throw .unsupported
            }
        }
        return (cover, check)
    }

    /// `listings`, newest first as read, in the order `query` asks for: by price, with those not priced in the
    /// marketplace's currency last, or by distance from the search's point, with those that have no place last.
    private func sorted(_ listings: [Listing], by query: ListingQuery) -> [Listing] {
        let currencyCode = indexing.currencyCode
        let price: (Listing) -> Listing.Pricing? = { listing in
            listing.content.pricing.flatMap { $0.currencyCode == currencyCode ? $0 : nil }
        }
        switch query.sort {
        case .priceLowToHigh:
            return Self.sorted(listings, ascending: true) { price($0)?.amount }
        case .priceHighToLow:
            return Self.sorted(listings, ascending: false) { price($0).map { $0.upperAmount ?? $0.amount } }
        case .nearest:
            guard case .around(let center, _) = query.area else { return listings }
            return Self.sorted(listings, ascending: true) { listing in
                listing.content.locality?.coordinate.map { center.distance(to: $0) }
            }
        case .relevance, .newest, .custom:
            return listings
        }
    }

    /// `listings` ordered by `key`, those with none last, and those alike in the order they came.
    private static func sorted<Key: Comparable>(
        _ listings: [Listing],
        ascending: Bool,
        by key: (Listing) -> Key?
    ) -> [Listing] {
        listings.sorted { first, second in
            switch (key(first), key(second)) {
            case let (first?, second?): ascending ? first < second : second < first
            case (.some, nil): true
            case (nil, _): false
            }
        }
    }

    /// The listings of `entries` that aren't among `shown` and the area doesn't serve, as the journal keeps them.
    private func notServed(
        _ entries: [JournalEntry],
        besides shown: [Listing]
    ) async throws(ListingsError) -> [Listing] {
        let shownIDs = Set(shown.map(\.id))
        let candidates = entries.map(\.listing).filter { !shownIDs.contains($0.id) }
        guard !candidates.isEmpty else { return [] }
        let targets = Set(candidates.map { AreaPost<Listing>.Target.address(Self.address(of: $0.id)) })
        let served = try await asking("read listings") { () async throws(AreaPostError) in
            try await area.posts(targets)
        }
        let servedIDs = Set(served.filter { $0.author == owner }.compactMap(listing(from:)).map(\.id))
        return candidates.filter { !servedIDs.contains($0.id) }
    }
}
