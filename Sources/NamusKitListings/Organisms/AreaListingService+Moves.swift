import Foundation
import NamusKitCore
import NamusKitPlaces

// Changing: posting, editing, the owner's moves and deleting.
extension AreaListingService {
    /// Throws ``ListingsError/unsupported``: the service has no photo host to keep photos on.
    public func upload(
        _ photo: Listing.Photo.Upload,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing.Photo {
        throw .unsupported
    }

    /// Not built yet.
    public func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        throw .unsupported
    }

    /// Not built yet.
    public func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        throw .unsupported
    }

    /// Not built yet.
    public func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        throw .unsupported
    }

    /// Not built yet.
    public func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        throw .unsupported
    }
}
