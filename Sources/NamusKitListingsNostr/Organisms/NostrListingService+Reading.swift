import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces

extension NostrListingService {
    // MARK: Reading

    /// A page of the live listings that match `query`, newest first unless the query orders them otherwise within the
    /// page.
    ///
    /// - Throws: ``ListingsError/unsupported`` for an area that's one of the backend's regions, which listings on
    ///   relays don't carry; ``ListingsError/notFound`` for a page mark the service didn't give; and the relay's
    ///   refusal of the read.
    public func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        let query = query.normalized(locale: nil)
        var filter = Filter(kinds: [codec.format.kind])
        if let categoryID = query.categoryID {
            guard codec.categories[categoryID] != nil else { return ListingResults(listings: [], totalCount: 0) }
            filter.tags["t"] = [categoryID.rawValue]
        }
        switch query.area {
        case .region:
            log.notice("Didn't search by a region: listings on relays carry none")
            throw .unsupported
        case .around(let center, let radius):
            if let cells = areaCells(around: Region(center: center, radius: radius)) {
                filter.tags["g"] = Set(cells.map(\.rawValue))
            }
        case nil:
            break
        }
        let read = try await self.page(of: filter, at: page)
        let date = now()
        let found = read.listings.filter { listing in
            listing.state(at: date, lifecycle: configuration.lifecycle) == .live
                && query.admits(listing, in: codec.categories)
        }
        log.info("Searched: \(found.count) of \(read.listings.count) listing(s) read matched")
        return ListingResults(listings: Self.sorted(found, by: query), nextPage: read.next)
    }

    /// The listing's newest version on the app's relay, with its moderators' newest decision.
    ///
    /// - Throws: ``ListingsError/notFound`` when the relay has none, or `id` isn't a listing's address in the codec's
    ///   format.
    public func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        guard let current = try await current(id) else { throw .notFound }
        return current.listing
    }

    /// A page of the signer's listings, in every state, newest first.
    public func ownListings(page: String?) async throws(ListingsError) -> ListingResults {
        let filter = Filter(authors: [signer.publicKey], kinds: [codec.format.kind])
        let read = try await self.page(of: filter, at: page)
        return ListingResults(listings: read.listings, nextPage: read.next)
    }

    // MARK: Working out answers

    /// A listing the app's relay has: as it's read, as its owner last published it, and the event that published it.
    struct Stored {
        /// The listing as it's read, with its moderators' decision.
        let listing: Listing
        /// The listing as its owner last published it.
        let published: Listing
        /// The event that published it.
        let event: Event
    }

    /// The listing `id` as the app's relay has it; nil when it has none.
    func current(_ id: Listing.ID) async throws(ListingsError) -> Stored? {
        guard let address = codec.address(of: id) else { return nil }
        let filter = Filter(authors: [address.author], kinds: [address.kind], tags: ["d": [address.identifier]])
        let events = try await relays.events(matching: [filter], on: [configuration.relay]).filter(filter.matches)
        guard let event = Self.newestFirst(events).first,
              let published = codec.listing(from: event), published.id == id else { return nil }
        guard let listing = try await moderated([published]).first else { return nil }
        return Stored(listing: listing, published: published, event: event)
    }

    /// The listings a page of `filter`'s events on the app's relay holds, newest first and each once, with their
    /// moderators' decisions, and the mark of the next page; nil after the last.
    ///
    /// - Throws: ``ListingsError/notFound`` for a mark the service didn't give.
    func page(of filter: Filter, at page: String?) async throws(ListingsError) -> (listings: [Listing], next: String?) {
        var mark: PageMark?
        if let page {
            guard let read = PageMark(text: page) else { throw .notFound }
            mark = read
        }
        var filter = filter
        let limit = configuration.pageSize + (mark?.seen.count ?? 0)
        filter.until = mark.map { Date(timeIntervalSince1970: TimeInterval($0.until)) }
        filter.limit = limit
        let read = try await relays.events(matching: [filter], on: [configuration.relay]).filter(filter.matches)
        let events = Array(Self.newestFirst(read).prefix(limit)).filter { mark?.seen.contains($0.id) != true }
        let next = read.count >= limit ? PageMark.after(events, continuing: mark)?.text : nil
        var seen: Set<Listing.ID> = []
        let listings = events.compactMap { event -> Listing? in
            guard let listing = codec.listing(from: event), seen.insert(listing.id).inserted else { return nil }
            return listing
        }
        return (try await moderated(listings), next)
    }

    /// `listings` with the newest decision the app's moderators labelled each with: a listing they rejected or
    /// removed is in that state.
    func moderated(_ listings: [Listing]) async throws(ListingsError) -> [Listing] {
        guard !configuration.moderators.isEmpty, !listings.isEmpty else { return listings }
        let filter = Filter(
            authors: configuration.moderators,
            kinds: [.label],
            tags: ["a": Set(listings.map(\.id.rawValue)), "L": [codec.format.moderationNamespace]]
        )
        let labels = try await relays.events(matching: [filter], on: [configuration.relay]).filter(filter.matches)
        var decisions: [Listing.ID: ModerationDecision] = [:]
        for label in Self.newestFirst(labels).reversed() {
            guard let (id, decision) = codec.decision(from: label) else { continue }
            decisions[id] = decision
        }
        return listings.map { listing in
            guard let decision = decisions[listing.id] else { return listing }
            var moderated = listing
            moderated.moderation = decision
            switch decision.outcome {
            case .rejected: moderated.state = .rejected
            case .removed: moderated.state = .removed
            case .approved, .reinstated, .recategorized: break
            }
            return moderated
        }
    }

    /// The cells covering `region` at the longest length the format tags that needs no more than
    /// ``maximumAreaCells``; nil when even the shortest needs more, and the relay is asked for every place.
    func areaCells(around region: Region) -> [Geohash]? {
        codec.format.geohashLengths.reversed().lazy.compactMap { length in
            Geohash.cells(covering: region, length: length, limit: Self.maximumAreaCells)
        }.first
    }

    /// `events` newest first; of two dated the same second, the one with the lower ID first, as relays keep it.
    static func newestFirst(_ events: [Event]) -> [Event] {
        events.sorted { first, second in
            first.createdAt != second.createdAt
                ? first.createdAt > second.createdAt
                : first.id.hexEncodedString() < second.id.hexEncodedString()
        }
    }

    /// `listings`, newest first, in the query's order: by price, with those without one last, or by distance from
    /// the area's centre.
    static func sorted(_ listings: [Listing], by query: ListingQuery) -> [Listing] {
        func price(_ listing: Listing) -> Decimal? { listing.content.pricing?.amount }
        switch query.sort {
        case .priceLowToHigh:
            return listings.stableSorted { first, second in
                guard let one = price(first) else { return false }
                return price(second).map { one < $0 } ?? true
            }
        case .priceHighToLow:
            return listings.stableSorted { first, second in
                guard let one = price(first) else { return false }
                return price(second).map { one > $0 } ?? true
            }
        case .nearest:
            guard case .around(let center, _) = query.area else { return listings }
            return listings.stableSorted { first, second in
                guard let one = first.content.locality?.coordinate else { return false }
                return second.content.locality?.coordinate.map {
                    center.distance(to: one) < center.distance(to: $0)
                } ?? true
            }
        case .relevance, .newest, .custom:
            return listings
        }
    }
}

extension Array {
    /// The elements in the order `areInIncreasingOrder` gives, those it doesn't order keeping their order.
    fileprivate func stableSorted(by areInIncreasingOrder: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { first, second in
            if areInIncreasingOrder(first.element, second.element) { return true }
            if areInIncreasingOrder(second.element, first.element) { return false }
            return first.offset < second.offset
        }.map(\.element)
    }
}
