import Foundation
import NamusKitCore
import NamusKitMedia
import NamusKitPlaces

// The hiding closure 0.1.0 took, kept for one minor version as a forwarder onto ListingVisibility.
extension AreaListingService {
    /// Creates a marketplace of area posts that keeps the listings `hiding` names out of every search, and out of every
    /// read but of the person's own, which show to them as their other listings do.
    ///
    /// - Parameters:
    ///   - owner: The person the service posts as, who must be `area`'s signer.
    ///   - area: Where listings are posted and read, signing as `owner`.
    ///   - categories: The marketplace's catalogue, every category's identifier a slug.
    ///   - indexing: How listings are filed as topics and labels.
    ///   - photos: Where listings' photos are published; nil, the default, for none.
    ///   - store: Where the journal is kept.
    ///   - directory: The journal's directory in `store`; "area-listings" by default.
    ///   - regions: The cells of a region a search names by its code; a geohash's text is its one cell by default.
    ///   - listingsCarryRegionCodes: Whether the area's listings keep their region codes; true by default.
    ///   - hiding: Whether a listing is kept out of every search, and out of every read unless it's the person's own.
    ///   - moderation: The marketplace's decisions on the listings with these identifiers; nil for none.
    ///   - savedListings: Where the person's saved listings are kept; nil, the default, leaves them to the device.
    ///   - policy: How listings are read and kept; ``Policy/standard`` by default.
    ///   - now: The date its changes and reads go by.
    ///   - log: Where to write what happens, under "listings.area".
    @available(*, deprecated, message: "Pass a ListingVisibility as visibility: instead of hiding:.")
    public init(
        owner: PersonID,
        area: some AreaPostService<Listing>,
        categories: CategoryTree,
        indexing: ListingIndexing,
        photos: (any PhotoHost)? = nil,
        store: some FileStore,
        directory: String = "area-listings",
        regions: @escaping @Sendable (String) -> AreaCover? = ListingIndexing.cells(ofRegion:),
        listingsCarryRegionCodes: Bool = true,
        hiding: @escaping @Sendable (Listing) -> Bool,
        moderation: (@Sendable (Set<Listing.ID>) async -> [Listing.ID: ListingModeration])? = nil,
        savedListings: (any SavedListingsSync)? = nil,
        policy: Policy = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            owner: owner,
            area: area,
            categories: categories,
            indexing: indexing,
            photos: photos,
            store: store,
            directory: directory,
            regions: regions,
            listingsCarryRegionCodes: listingsCarryRegionCodes,
            visibility: ListingVisibility(hiding: hiding),
            moderation: moderation,
            savedListings: savedListings,
            policy: policy,
            now: now,
            log: log
        )
    }
}
