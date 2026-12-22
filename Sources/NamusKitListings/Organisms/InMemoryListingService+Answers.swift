import Foundation
import NamusKitCore
import NamusKitPlaces

extension InMemoryListingService {
    // MARK: The catalogue

    /// The categories it was given.
    public func categories() async throws(ListingsError) -> [ListingCategory] {
        try await arrive(.categories)
        return storedCategories
    }

    /// The options of a choice attribute in a category's schema offered for the values chosen: the loaded options it
    /// was given for one that loads them, or the schema's own.
    ///
    /// - Throws: ``ListingsError/notFound`` when the category it holds has no such choice attribute.
    public func options(
        for key: ListingAttribute.Key,
        in category: ListingCategory.ID,
        given chosen: [ListingAttribute.Key: AttributeValue]
    ) async throws(ListingsError) -> [ListingAttribute.Option] {
        try await arrive(.options(key, in: category))
        let schema = storedCategories.first { $0.id == category }?.schema
        guard let attribute = schema?.attributes.first(where: { $0.key == key }),
              case .choice(let choice) = attribute.kind
        else { throw .notFound }
        guard case .loaded = choice.options else { return attribute.offeredOptions(given: chosen) }
        return storedOptions[key, default: []].filter { $0.condition?.holds(for: chosen) ?? true }
    }

    /// The packages it sells.
    public func packages() async throws(ListingsError) -> [ListingPackage] {
        try await arrive(.packages)
        return storedPackages
    }

    // MARK: Reading

    /// A page of the live listings that match the query, in the order they were given and made.
    public func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        try await arrive(.search(query, page: page))
        let date = now()
        let query = query.normalized(locale: nil)
        let tree = try? CategoryTree(storedCategories)
        let matches = listings.filter { listing in
            listing.state(at: date, lifecycle: lifecycle) == .live && Self.does(listing, match: query, in: tree)
        }
        let found = try self.page(of: matches, at: page)
        return ListingResults(listings: found.items, nextPage: found.next, totalCount: matches.count)
    }

    /// The listing, as it holds it now.
    public func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        try await arrive(.listing(id))
        guard let listing = listings.first(where: { $0.id == id }) else { throw .notFound }
        return listing
    }

    /// A page of the account's listings, in every state.
    public func ownListings(page: String?) async throws(ListingsError) -> ListingResults {
        try await arrive(.ownListings(page: page))
        let own = listings.filter { $0.owner == account }
        let found = try self.page(of: own, at: page)
        return ListingResults(listings: found.items, nextPage: found.next, totalCount: own.count)
    }

    /// A page of the offers the account made or was made.
    public func offers(page: String?) async throws(ListingsError) -> ListingOffer.Results {
        try await arrive(.offers(page: page))
        let own = storedOffers.filter { $0.buyer == account || $0.seller == account }
        let found = try self.page(of: own, at: page)
        return ListingOffer.Results(offers: found.items, nextPage: found.next)
    }

    /// The account's saved searches.
    public func savedSearches() async throws(ListingsError) -> [SavedSearch] {
        try await arrive(.savedSearches)
        return storedSearches
    }

    /// The account's saved listings, in the order they were saved.
    public func savedListings() async throws(ListingsError) -> [SavedListing] {
        try await arrive(.savedListings)
        return storedSavedListings
    }

    /// The account's allowances, with the uses it counted.
    public func allowances() async throws(ListingsError) -> [Allowance] {
        try await arrive(.allowances)
        return storedAllowances
    }

    // MARK: Changing

    /// The photo, kept at an address under `https://photos.invalid/`, which never resolves.
    public func upload(
        _ photo: Listing.Photo.Upload,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing.Photo {
        try await change(.upload(photo.id, key: key)) { () throws(ListingsError) in
            storedPhotos.insert(photo.id)
            return Listing.Photo(
                id: photo.id, url: URL(string: "https://photos.invalid")?.appending(path: photo.id.rawValue)
            )
        }
    }

    /// Deletes a photo it keeps.
    ///
    /// - Throws: ``ListingsError/notFound`` for a photo it doesn't keep.
    public func deletePhoto(_ photo: Listing.Photo, key: ListingWrite.ID) async throws(ListingsError) {
        try await change(.deletePhoto(photo.id, key: key)) { () throws(ListingsError) in
            guard storedPhotos.remove(photo.id) != nil else { throw .notFound }
        }
    }

    /// A new listing, live or in review, using an allowance when listings are metered.
    ///
    /// - Throws: ``ListingsError/invalid(_:)`` for a category it doesn't hold, and as ``InMemoryListingService``
    ///   says.
    public func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await change(.create(in: category, key: key)) { () throws(ListingsError) in
            try creating(content, in: category)
        }
    }

    /// The listing with its new content, against its revision when one is given.
    public func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await change(.update(id, baseRevision: baseRevision, key: key)) { () throws(ListingsError) in
            let index = try ownIndex(of: id)
            var listing = listings[index]
            if let baseRevision, baseRevision != listing.revision {
                throw .conflict
            }
            try checkHolds(category)
            let date = now()
            guard let state = nextState(after: .edit, from: listing.state(at: date, lifecycle: lifecycle)) else {
                throw .notAllowed
            }
            listing.categoryID = category
            listing.content = content
            settle(&listing, in: state, at: date)
            listings[index] = listing
            return listing
        }
    }

    /// The listing after the owner's move.
    public func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await change(.apply(move, to: id, key: key)) { () throws(ListingsError) in
            let index = try ownIndex(of: id)
            var listing = listings[index]
            let date = now()
            guard move != .edit, lifecycle.ownerMoves(for: listing, at: date).contains(move),
                  let state = nextState(after: move, from: listing.state(at: date, lifecycle: lifecycle))
            else { throw .notAllowed }
            if move == .close {
                listing.closing = closing
            }
            if move == .renew {
                listing.expirationDate = nil
            }
            settle(&listing, in: state, at: date)
            listings[index] = listing
            return listing
        }
    }

    /// Deletes the listing, in a state the lifecycle lets its owner delete it from.
    public func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await change(.delete(id, key: key)) { () throws(ListingsError) in
            let index = try ownIndex(of: id)
            guard lifecycle.canDelete(listings[index], at: now()) else { throw .notAllowed }
            listings.remove(at: index)
        }
    }

    /// The offer after the account's step, through the negotiation.
    public func send(_ step: ListingOffer.Step, key: ListingWrite.ID) async throws(ListingsError) -> ListingOffer {
        try await change(.send(step.offerID, key: key)) { () throws(ListingsError) in
            try taking(step, by: account)
        }
    }

    /// The search, kept under its identifier, replacing the one there.
    public func save(_ search: SavedSearch, key: ListingWrite.ID) async throws(ListingsError) -> SavedSearch {
        try await change(.save(search.id, key: key)) { () throws(ListingsError) in
            if let index = storedSearches.firstIndex(where: { $0.id == search.id }) {
                storedSearches[index] = search
            } else {
                storedSearches.append(search)
            }
            return search
        }
    }

    /// Deletes the saved search.
    public func deleteSearch(_ id: SavedSearch.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await change(.deleteSearch(id, key: key)) { () throws(ListingsError) in
            guard let index = storedSearches.firstIndex(where: { $0.id == id }) else { throw .notFound }
            storedSearches.remove(at: index)
        }
    }

    /// The saved search, viewed at `date`, with no new listings since.
    public func markViewed(
        _ id: SavedSearch.ID,
        at date: Date,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> SavedSearch {
        try await change(.markViewed(id, key: key)) { () throws(ListingsError) in
            guard let index = storedSearches.firstIndex(where: { $0.id == id }) else { throw .notFound }
            storedSearches[index].lastViewedDate = date
            storedSearches[index].newListingCount = 0
            return storedSearches[index]
        }
    }

    /// Saves the listing, dated by its clock, or unsaves it.
    ///
    /// - Throws: ``ListingsError/notFound`` for saving a listing it doesn't hold and hasn't saved.
    public func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await change(.setSaved(isSaved, for: id, key: key)) { () throws(ListingsError) in
            let index = storedSavedListings.firstIndex { $0.listingID == id }
            switch (isSaved, index) {
            case (true, nil):
                guard listings.contains(where: { $0.id == id }) else { throw .notFound }
                storedSavedListings.append(SavedListing(listingID: id, savedDate: now()))
            case (false, let index?):
                storedSavedListings.remove(at: index)
            case (true, _?), (false, nil):
                break
            }
        }
    }

    /// Takes the report of a listing it holds.
    public func report(_ report: ListingReport, key: ListingWrite.ID) async throws(ListingsError) {
        try await change(.report(report.listingID, key: key)) { () throws(ListingsError) in
            guard listings.contains(where: { $0.id == report.listingID }) else { throw .notFound }
        }
    }

    /// The account's allowances once the package is granted.
    ///
    /// - Throws: ``ListingsError/notFound`` for a package it doesn't sell, and ``ListingsError/notAllowed`` for one
    ///   for one listing without the account's listing.
    public func redeem(_ order: PackageOrder) async throws(ListingsError) -> [Allowance] {
        try await change(.redeem(order.packageID, key: order.key)) { () throws(ListingsError) in
            try redeeming(order)
        }
    }

    // MARK: Working out answers

    /// A new listing of `content` in `category`, live or in review, using an allowance.
    private func creating(_ content: ListingContent, in category: ListingCategory.ID) throws(ListingsError) -> Listing {
        try checkHolds(category)
        let date = now()
        guard let state = nextState(after: .submit, from: .draft) else { throw .notAllowed }
        let ledger = AllowanceLedger(storedAllowances)
        let path = (try? CategoryTree(storedCategories))?.path(to: category).map(\.id) ?? [category]
        switch ledger.choice(for: .listings, categoryPath: path, regionCode: content.locality?.regionCode, at: date) {
        case .notRequired:
            break
        case .unlimited(let id), .available(let id, _):
            if let index = storedAllowances.firstIndex(where: { $0.id == id }) {
                storedAllowances[index].used += 1
            }
        case .exhausted:
            throw .allowanceNeeded(.listings)
        }
        var id: Listing.ID = madeID("listing")
        while listings.contains(where: { $0.id == id }) {
            id = madeID("listing")
        }
        var listing = Listing(
            id: id, owner: account, categoryID: category, content: content, state: .draft, modificationDate: date
        )
        settle(&listing, in: state, at: date)
        listings.append(listing)
        return listing
    }

    /// Checks it holds `category`.
    ///
    /// - Throws: ``ListingsError/invalid(_:)`` with the category not one of the options.
    private func checkHolds(_ category: ListingCategory.ID) throws(ListingsError) {
        guard storedCategories.contains(where: { $0.id == category }) else {
            throw .invalid([ListingProblem(.category, .notAnOption)])
        }
    }

    /// Grants what the order's package bought: allowances, or the placements of a package for one listing.
    private func redeeming(_ order: PackageOrder) throws(ListingsError) -> [Allowance] {
        guard let package = storedPackages.first(where: { $0.id == order.packageID }) else { throw .notFound }
        var listingIndex: Int?
        if package.appliesToOneListing {
            guard let listingID = order.listingID else { throw .notAllowed }
            listingIndex = try ownIndex(of: listingID)
        }
        let date = now()
        let endDate = package.validity.map { date.addingTimeInterval($0.timeInterval) }
        func grant(_ purpose: Allowance.Purpose, _ count: Int) {
            storedAllowances.append(Allowance(
                id: madeID("allowance"), purpose: purpose, scope: package.scope, granted: count,
                source: .package(package.id), endDate: endDate
            ))
        }
        for packageGrant in package.grants {
            switch packageGrant {
            case .listings(let count):
                grant(.listings, count)
            case .other(let words, let count):
                grant(.other(words), count)
            case .placement(let kind, let duration, let count):
                guard let listingIndex else {
                    grant(.placement(kind), count)
                    continue
                }
                for turn in 0..<max(0, count) {
                    let startDate = date.addingTimeInterval((duration * turn).timeInterval)
                    listings[listingIndex].placements.append(Listing.Placement(
                        id: madeID("placement"), kind: kind, isPaid: package.price > 0, state: .active,
                        startDate: startDate, endDate: startDate.addingTimeInterval(duration.timeInterval)
                    ))
                }
            }
        }
        return storedAllowances
    }

    /// Whether `listing` matches a normalized `query`: every word in its folded title and details, in the category
    /// or one under it in `tree`, and its attributes, price and place within the query's.
    private static func does(_ listing: Listing, match query: ListingQuery, in tree: CategoryTree?) -> Bool {
        let content = listing.content
        if query.text.isEmpty == false {
            let text = TextFolding.fold(content.title + "\n" + content.details, locale: nil)
            guard query.text.split(separator: " ").allSatisfy({ TextFolding.finds(String($0), in: text) }) else {
                return false
            }
        }
        if let categoryID = query.categoryID {
            let isWithin = tree?.isWithin(listing.categoryID, categoryID) ?? (listing.categoryID == categoryID)
            guard isWithin else { return false }
        }
        guard query.constraints.allSatisfy({ $0.value.admits(content.attributes[$0.key]) }) else { return false }
        if let price = query.price {
            guard let amount = content.pricing?.amount, price.contains(amount) else { return false }
        }
        if let area = query.area {
            guard area.holds(content.locality) else { return false }
        }
        return true
    }
}

extension ListingQuery.Constraint {
    /// Whether a listing's value for the attribute meets the constraint; a missing value meets none.
    fileprivate func admits(_ value: AttributeValue?) -> Bool {
        switch (self, value) {
        case (.anyOf(let options), .choice(let chosen)?): chosen.isDisjoint(with: options) == false
        case (.between(let bounds), .number(let number)?): bounds.contains(number)
        case (.between(let bounds), .money(let amount, _)?): bounds.contains(amount)
        case (.isOn, .flag(true)?): true
        default: false
        }
    }
}

extension ListingQuery.Area {
    /// Whether a listing at `locality` is in the area: in its region, or within its radius.
    fileprivate func holds(_ locality: Listing.Locality?) -> Bool {
        switch self {
        case .region(let code): locality?.regionCode == code
        case .around(let center, let radius): locality?.coordinate.map { center.distance(to: $0) <= radius } ?? false
        }
    }
}
