import Foundation

/// The marketplace's backend, as the kit asks it for its catalogue, its listings and offers, and to make changes:
/// whatever holds the marketplace, a server of the app's own or a set of relays, answers through an adapter of this
/// protocol.
///
/// The protocol names no transport, address or wire format: an adapter owns those, and maps its own failures onto
/// ``ListingsError``, logging its transport's details itself. The kit's ``InMemoryListingService`` is one adapter,
/// for tests and previews.
///
/// **Changes, once each.** Every change carries a key, a ``ListingWrite/ID`` made on the device, and sending it again
/// after a lost answer must change nothing more: the backend applies each key once and answers a repeat as it
/// answered the first. How is the adapter's business, such as a header the server keeps answers under, or an event
/// signed once per key, whose identifier the relays already hold. Offers, saved searches and photos keep the
/// identifiers the device made for them.
///
/// **Revisions.** A ``Listing/revision`` is the backend's, and optional: an edit sends back the one it began from, and
/// whether an edit against an older one is refused with ``ListingsError/conflict`` or the newest edit simply wins is
/// the adapter's to say.
///
/// **Parts a backend may not have.** Attribute options loaded on demand, packages, offers, saved searches, saved
/// listings, allowances, redeeming a package and deleting a photo have default implementations that throw
/// ``ListingsError/unsupported``, which means "this marketplace has none": the part stays empty, and no error is
/// shown.
///
/// **Reports** aren't the service's: a listing is reported as an item through NamusKitModeration's report desk, with
/// ``Listing/reportSubject``, so they reach the operator however the listings are kept.
public protocol ListingService: Sendable {
    // MARK: The catalogue

    /// The marketplace's categories, each with its schema, parents before their children.
    func categories() async throws(ListingsError) -> [ListingCategory]

    /// The options of an attribute whose options load on demand, for a listing in `category` with the values
    /// already `chosen`, such as the models of the make chosen.
    ///
    /// - Parameters:
    ///   - key: The attribute.
    ///   - category: The listing's category, whose schema has the attribute.
    ///   - chosen: The listing's attribute values so far.
    func options(
        for key: ListingAttribute.Key,
        in category: ListingCategory.ID,
        given chosen: [ListingAttribute.Key: AttributeValue]
    ) async throws(ListingsError) -> [ListingAttribute.Option]

    /// The packages the marketplace sells.
    func packages() async throws(ListingsError) -> [ListingPackage]

    // MARK: Reading

    /// A page of the live listings that match `query`.
    ///
    /// - Parameters:
    ///   - query: What the person searches for.
    ///   - page: The mark of the page to read, from the last page's ``ListingResults/nextPage``; nil for the first.
    func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults

    /// The listing with the identifier `id`, as the backend holds it now.
    ///
    /// - Throws: ``ListingsError/notFound`` when there's none, or no longer one.
    func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing

    /// A page of the person's own listings, in every state.
    ///
    /// - Parameter page: The mark of the page to read; nil for the first.
    func ownListings(page: String?) async throws(ListingsError) -> ListingResults

    /// A page of the offers the person made or was made, on any listing.
    ///
    /// - Parameter page: The mark of the page to read; nil for the first.
    func offers(page: String?) async throws(ListingsError) -> ListingOffer.Results

    /// The searches the person saved.
    func savedSearches() async throws(ListingsError) -> [SavedSearch]

    /// The listings the person saved, each with when they saved it, those that have gone included.
    func savedListings() async throws(ListingsError) -> [SavedListing]

    /// The person's allowances, as the backend counts them now.
    func allowances() async throws(ListingsError) -> [Allowance]

    // MARK: Changing

    /// Keeps a photo for a listing, before the listing that shows it is created or changed.
    ///
    /// - Parameters:
    ///   - photo: The photo, prepared for upload, under the identifier the device made for it.
    ///   - key: The change's key, which the backend applies once.
    /// - Returns: The photo as the backend keeps it, with where it's kept.
    func upload(_ photo: Listing.Photo.Upload, key: ListingWrite.ID) async throws(ListingsError) -> Listing.Photo

    /// Deletes a photo kept for a listing that no listing shows, such as one removed from a draft after its upload.
    ///
    /// - Parameters:
    ///   - photo: The photo as ``upload(_:key:)`` gave it back.
    ///   - key: The change's key, which the backend applies once.
    func deletePhoto(_ photo: Listing.Photo, key: ListingWrite.ID) async throws(ListingsError)

    /// Publishes a new listing in `category`, as the person submits it, using one of their allowances when the
    /// marketplace meters listings.
    ///
    /// - Parameters:
    ///   - category: The listing's category.
    ///   - content: What the owner wrote, fitted to the category's schema.
    ///   - key: The change's key, which the backend applies once.
    /// - Returns: The listing as the backend now holds it: in review or live.
    /// - Throws: ``ListingsError/invalid(_:)`` with the content's problems, and
    ///   ``ListingsError/allowanceNeeded(_:)`` when none is left.
    func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing

    /// Changes what one of the person's listings says.
    ///
    /// - Parameters:
    ///   - id: The listing.
    ///   - category: Its category, which an edit may change.
    ///   - content: What it says now, fitted to the category's schema.
    ///   - baseRevision: The ``Listing/revision`` the edit began from; nil when the backend keeps none.
    ///   - key: The change's key, which the backend applies once.
    /// - Returns: The listing as the backend now holds it.
    func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing

    /// Makes an owner's move on one of the person's listings.
    ///
    /// - Parameters:
    ///   - move: The move; one the owner makes, other than ``Listing/Move/edit``, which is
    ///     ``update(_:in:to:baseRevision:key:)``.
    ///   - id: The listing.
    ///   - closing: How it closed, when the move is ``Listing/Move/close``; nil otherwise.
    ///   - key: The change's key, which the backend applies once.
    /// - Returns: The listing as the backend now holds it.
    /// - Throws: ``ListingsError/notAllowed`` when the listing's state doesn't allow the move.
    func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing

    /// Deletes one of the person's listings.
    ///
    /// - Parameters:
    ///   - id: The listing.
    ///   - key: The change's key, which the backend applies once.
    func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError)

    /// Makes an offer, or answers one, as the person.
    ///
    /// - Parameters:
    ///   - step: The make or the answer.
    ///   - key: The change's key, which the backend applies once.
    /// - Returns: The offer as the step leaves it.
    func send(_ step: ListingOffer.Step, key: ListingWrite.ID) async throws(ListingsError) -> ListingOffer

    /// Saves a search, or changes one saved, under the identifier the device made for it.
    ///
    /// - Parameters:
    ///   - search: The search.
    ///   - key: The change's key, which the backend applies once.
    /// - Returns: The search as the backend keeps it.
    func save(_ search: SavedSearch, key: ListingWrite.ID) async throws(ListingsError) -> SavedSearch

    /// Deletes a saved search.
    ///
    /// - Parameters:
    ///   - id: The search.
    ///   - key: The change's key, which the backend applies once.
    func deleteSearch(_ id: SavedSearch.ID, key: ListingWrite.ID) async throws(ListingsError)

    /// Notes that the person looked at a saved search's results at `date`, so its new listings count from then.
    ///
    /// - Parameters:
    ///   - id: The search.
    ///   - date: When they looked.
    ///   - key: The change's key, which the backend applies once.
    /// - Returns: The search as the backend keeps it.
    func markViewed(_ id: SavedSearch.ID, at date: Date, key: ListingWrite.ID) async throws(ListingsError)
        -> SavedSearch

    /// Saves a listing in the person's saved listings, dated as the backend applies the change, or unsaves it.
    ///
    /// Saving a listing already saved keeps the date it was saved, and unsaving one that isn't saved changes nothing.
    ///
    /// - Parameters:
    ///   - isSaved: Whether the listing is to be saved.
    ///   - id: The listing.
    ///   - key: The change's key, which the backend applies once.
    func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError)

    /// Grants what a package bought, once the person has paid for it, once for the order's key.
    ///
    /// - Parameter order: The package bought, the listing it's for when it's for one, and the proof of payment.
    /// - Returns: The person's allowances once it's granted.
    func redeem(_ order: PackageOrder) async throws(ListingsError) -> [Allowance]
}

extension ListingService {
    /// Throws ``ListingsError/unsupported``: the marketplace loads no options on demand.
    public func options(
        for key: ListingAttribute.Key,
        in category: ListingCategory.ID,
        given chosen: [ListingAttribute.Key: AttributeValue]
    ) async throws(ListingsError) -> [ListingAttribute.Option] {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace sells no packages.
    public func packages() async throws(ListingsError) -> [ListingPackage] {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace takes no offers.
    public func offers(page: String?) async throws(ListingsError) -> ListingOffer.Results {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace keeps no saved searches.
    public func savedSearches() async throws(ListingsError) -> [SavedSearch] {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace keeps no saved listings.
    public func savedListings() async throws(ListingsError) -> [SavedListing] {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace meters nothing.
    public func allowances() async throws(ListingsError) -> [Allowance] {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace deletes no photos it keeps.
    public func deletePhoto(_ photo: Listing.Photo, key: ListingWrite.ID) async throws(ListingsError) {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace takes no offers.
    public func send(_ step: ListingOffer.Step, key: ListingWrite.ID) async throws(ListingsError) -> ListingOffer {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace keeps no saved searches.
    public func save(_ search: SavedSearch, key: ListingWrite.ID) async throws(ListingsError) -> SavedSearch {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace keeps no saved searches.
    public func deleteSearch(_ id: SavedSearch.ID, key: ListingWrite.ID) async throws(ListingsError) {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace keeps no saved searches.
    public func markViewed(_ id: SavedSearch.ID, at date: Date, key: ListingWrite.ID) async throws(ListingsError)
        -> SavedSearch {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace keeps no saved listings.
    public func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: a listing is reported through NamusKitModeration's report desk now, as an
    /// item with ``Listing/reportSubject``, and no backend takes a report through this service.
    @available(*, deprecated, message: "Use NamusKitModeration's ReportDesk.file(_:) on Listing.reportSubject instead.")
    public func report(_ report: ListingReport, key: ListingWrite.ID) async throws(ListingsError) {
        throw .unsupported
    }

    /// Throws ``ListingsError/unsupported``: the marketplace sells no packages.
    public func redeem(_ order: PackageOrder) async throws(ListingsError) -> [Allowance] {
        throw .unsupported
    }
}
