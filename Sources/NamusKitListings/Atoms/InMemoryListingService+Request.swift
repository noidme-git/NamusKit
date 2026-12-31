import Foundation

extension InMemoryListingService {
    // swiftlint:disable identifier_name - created in a category, applied to a listing: the words read best
    /// A call the service was asked, with the identifiers it named and, for a change, its key.
    ///
    /// A search records its query, so a test can check what was asked; the service is a stand-in for tests and
    /// previews, and never logs.
    public enum Request: Sendable, Hashable {
        /// ``InMemoryListingService/categories()``.
        case categories
        /// ``InMemoryListingService/options(for:in:given:)`` for an attribute in a category.
        case options(ListingAttribute.Key, in: ListingCategory.ID)
        /// ``InMemoryListingService/packages()``.
        case packages
        /// ``InMemoryListingService/search(_:page:)`` with a query, for a page.
        case search(ListingQuery, page: String?)
        /// ``InMemoryListingService/listing(_:)`` for a listing.
        case listing(Listing.ID)
        /// ``InMemoryListingService/ownListings(page:)`` for a page.
        case ownListings(page: String?)
        /// ``InMemoryListingService/offers(page:)`` for a page.
        case offers(page: String?)
        /// ``InMemoryListingService/savedSearches()``.
        case savedSearches
        /// ``InMemoryListingService/savedListings()``.
        case savedListings
        /// ``InMemoryListingService/allowances()``.
        case allowances
        /// ``InMemoryListingService/upload(_:key:)`` of a photo.
        case upload(Listing.Photo.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/deletePhoto(_:key:)`` of a photo.
        case deletePhoto(Listing.Photo.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/create(in:_:key:)`` in a category.
        case create(in: ListingCategory.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/update(_:in:to:baseRevision:key:)`` of a listing, from a revision.
        case update(Listing.ID, baseRevision: String?, key: ListingWrite.ID)
        /// ``InMemoryListingService/apply(_:to:closing:key:)`` of a move to a listing.
        case apply(Listing.Move, to: Listing.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/delete(_:key:)`` of a listing.
        case delete(Listing.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/send(_:key:)`` of a step of an offer.
        case send(ListingOffer.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/save(_:key:)`` of a search.
        case save(SavedSearch.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/deleteSearch(_:key:)`` of a search.
        case deleteSearch(SavedSearch.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/markViewed(_:at:key:)`` of a search.
        case markViewed(SavedSearch.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/setSaved(_:for:key:)``, saving a listing or unsaving it.
        case setSaved(Bool, for: Listing.ID, key: ListingWrite.ID)
        /// A report of a listing, under the change's key: the service takes none any more, so it records none.
        @available(
            *, deprecated, message: "Use NamusKitModeration's ReportDesk.file(_:) on Listing.reportSubject instead."
        )
        case report(Listing.ID, key: ListingWrite.ID)
        /// ``InMemoryListingService/redeem(_:)`` of a package, under the order's key.
        case redeem(ListingPackage.ID, key: ListingWrite.ID)

        /// The kind of call, without what it named.
        public var kind: Kind {
            switch self {
            case .categories: .categories
            case .options: .options
            case .packages: .packages
            case .search: .search
            case .listing: .listing
            case .ownListings: .ownListings
            case .offers: .offers
            case .savedSearches: .savedSearches
            case .savedListings: .savedListings
            case .allowances: .allowances
            case .upload: .upload
            case .deletePhoto: .deletePhoto
            case .create: .create
            case .update: .update
            case .apply: .apply
            case .delete: .delete
            case .send: .send
            case .save: .save
            case .deleteSearch: .deleteSearch
            case .markViewed: .markViewed
            case .setSaved: .setSaved
            case .report: .deprecatedReport
            case .redeem: .redeem
            }
        }

        /// The change's key; nil for a call that reads.
        public var key: ListingWrite.ID? {
            switch self {
            case .upload(_, let key), .deletePhoto(_, let key), .create(_, let key), .update(_, _, let key),
                 .apply(_, _, let key), .delete(_, let key), .send(_, let key), .save(_, let key),
                 .deleteSearch(_, let key), .markViewed(_, let key), .setSaved(_, _, let key), .report(_, let key),
                 .redeem(_, let key):
                key
            case .categories, .options, .packages, .search, .listing, .ownListings, .offers, .savedSearches,
                 .savedListings, .allowances:
                nil
            }
        }
    }
    // swiftlint:enable identifier_name
}

extension InMemoryListingService.Request {
    /// A kind of call, one for each of ``ListingService``'s requirements.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// ``InMemoryListingService/categories()``.
        case categories
        /// ``InMemoryListingService/options(for:in:given:)``.
        case options
        /// ``InMemoryListingService/packages()``.
        case packages
        /// ``InMemoryListingService/search(_:page:)``.
        case search
        /// ``InMemoryListingService/listing(_:)``.
        case listing
        /// ``InMemoryListingService/ownListings(page:)``.
        case ownListings
        /// ``InMemoryListingService/offers(page:)``.
        case offers
        /// ``InMemoryListingService/savedSearches()``.
        case savedSearches
        /// ``InMemoryListingService/savedListings()``.
        case savedListings
        /// ``InMemoryListingService/allowances()``.
        case allowances
        /// ``InMemoryListingService/upload(_:key:)``.
        case upload
        /// ``InMemoryListingService/deletePhoto(_:key:)``.
        case deletePhoto
        /// ``InMemoryListingService/create(in:_:key:)``.
        case create
        /// ``InMemoryListingService/update(_:in:to:baseRevision:key:)``.
        case update
        /// ``InMemoryListingService/apply(_:to:closing:key:)``.
        case apply
        /// ``InMemoryListingService/delete(_:key:)``.
        case delete
        /// ``InMemoryListingService/send(_:key:)``.
        case send
        /// ``InMemoryListingService/save(_:key:)``.
        case save
        /// ``InMemoryListingService/deleteSearch(_:key:)``.
        case deleteSearch
        /// ``InMemoryListingService/markViewed(_:at:key:)``.
        case markViewed
        /// ``InMemoryListingService/setSaved(_:for:key:)``.
        case setSaved
        /// A report of a listing, which the service no longer takes.
        @available(
            *, deprecated, message: "Use NamusKitModeration's ReportDesk.file(_:) on Listing.reportSubject instead."
        )
        case report
        /// ``InMemoryListingService/redeem(_:)``.
        case redeem
    }
}

extension InMemoryListingService.Request.Kind {
    /// Every kind of call, in the order they're declared, the deprecated ``report`` among them.
    public static var allCases: [Self] {
        // Written out while a case is deprecated, since Swift makes this list itself only when no case has an
        // availability; it goes back to Swift's own list when `report` goes.
        [
            .categories, .options, .packages, .search, .listing, .ownListings, .offers, .savedSearches,
            .savedListings, .allowances, .upload, .deletePhoto, .create, .update, .apply, .delete, .send, .save,
            .deleteSearch, .markViewed, .setSaved, .deprecatedReport, .redeem
        ]
    }

    /// ``report``: the deprecated case, named in this one place, for the kind of a call recorded as a report and for
    /// ``allCases``. Its deprecation is ignored here alone, so the kit builds without the warning until the case goes.
    @diagnose(DeprecatedDeclaration, as: ignored)
    fileprivate static var deprecatedReport: Self {
        .report
    }
}
