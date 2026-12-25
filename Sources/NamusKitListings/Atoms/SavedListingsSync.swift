/// Where a marketplace that has no server of its own keeps the listings a person saved, so they follow the person
/// from one device to another: a private list on relays, say, or the app's own sync.
///
/// ``AreaListingService`` saves listings through one when it's given one; without one it keeps none, and
/// ``ListingCenter`` keeps them on the device alone. The requirements are ``ListingService``'s own for saved listings,
/// with the same promises, so an adapter that holds a person's saved listings can be both.
///
/// An adapter maps its own failures onto ``ListingsError``, and logs its own transport's details by counts and codes:
/// never a listing it names.
public protocol SavedListingsSync: Sendable {
    /// The listings the person saved, each with when they saved it, those that have gone included.
    func savedListings() async throws(ListingsError) -> [SavedListing]

    /// Saves a listing in the person's saved listings, dated as the change is applied, or unsaves it.
    ///
    /// Saving a listing already saved keeps the date it was saved, and unsaving one that isn't saved changes nothing.
    ///
    /// - Parameters:
    ///   - isSaved: Whether the listing is to be saved.
    ///   - id: The listing.
    ///   - key: The change's key, which is applied once.
    func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError)
}
