import Foundation
import NamusKitCore
import NamusKitPlaces

// Reading: searches, one listing, and the person's own.
extension AreaListingService {
    /// A page of the live listings that match `query`: read from the area page after page, the area as its cells,
    /// the category as its one topic and the price as the bands it reaches, until the posts read hold
    /// ``Policy/pageSize`` matches or number ``Policy/scanLimit``, then checked on the device; with no total count.
    ///
    /// The newest come first, as the area gives them, for ``ListingQuery/Sort/newest`` and for
    /// ``ListingQuery/Sort/relevance``, which the area doesn't rank; the prices and the distance from a search's point
    /// order the page read. A listing the app hides is never among them.
    ///
    /// - Throws: ``ListingsError/malformed`` for a page mark the area didn't give, and as the area answers.
    public func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        var cursor = try Self.cursor(page)
        let cover = cover(of: query.area)
        let narrowing = AreaPostQuery(
            topics: query.categoryID.flatMap(indexing.topic(for:)).map { [$0] } ?? [],
            labels: query.price.flatMap(indexing.labels(overlapping:)).map(Set.init) ?? []
        )
        var read = AreaFeedState<Listing>(policy: AreaFeedState.Policy(capacity: nil))
        var scanned = 0
        var matches: [Listing] = []
        repeat {
            let areaPage = try await asking("read a page") { () async throws(AreaPostError) in
                try await area.page(in: cover, matching: narrowing, after: cursor)
            }
            let date = now()
            for post in areaPage.posts {
                _ = read.apply(.post(post), at: date)
            }
            scanned += areaPage.posts.count
            cursor = areaPage.posts.isEmpty ? nil : areaPage.next
            matches = read.posts.compactMap(listing(from:)).filter { listing in
                listing.state(at: date) == .live && !hiding(listing) && query.matches(
                    listing,
                    in: tree,
                    currencyCode: indexing.currencyCode,
                    locale: nil,
                    areaTolerance: policy.areaTolerance
                )
            }
        } while cursor != nil && matches.count < policy.pageSize && scanned < policy.scanLimit
        let rest = cursor == nil ? "none left" : "more to read"
        log.debug("Searched \(scanned) posts: \(matches.count) matches, \(public: rest)")
        return ListingResults(listings: sorted(matches, by: query), nextPage: cursor?.rawValue)
    }

    /// Not built yet.
    public func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        throw .unsupported
    }

    /// Not built yet.
    public func ownListings(page: String?) async throws(ListingsError) -> ListingResults {
        throw .unsupported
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

    /// The cells a search reads: those covering the circle around a point, a region's own, or everywhere for a region
    /// the app doesn't know or no area at all.
    private func cover(of area: ListingQuery.Area?) -> AreaCover {
        switch area {
        case .around(let center, let radius):
            AreaCover(Region(center: center, radius: radius), budget: policy.cellBudget)
        case .region(let code): regions(code) ?? .everywhere
        case nil: .everywhere
        }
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
}
