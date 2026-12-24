import Foundation

/// What a ``ListingCenter`` holds for the person: the marketplace's catalogue, their own listings and the listings they
/// looked at, their drafts, offers, saved searches, saved listings and allowances, and the changes on their way to the
/// backend.
///
/// It holds what the backend confirmed, with the moves time makes applied (``advanced(to:lifecycle:)``), and never a
/// change before the backend applies it, except a saved listing: ``writes`` say what's on its way, so a screen can show
/// that a change is being sent beside the value the backend holds. Saving a listing and unsaving it show at once, in
/// ``savedListings``.
///
/// A centre's snapshot also records when its clock last passed a moment time changes what the snapshot shows, so two
/// snapshots that hold the same differ across such a moment and a stream hands the later one on.
///
/// Its listings, drafts, offers and searches are the person's data: code that logs writes only counts and identifiers,
/// redacted.
public struct ListingsSnapshot: Sendable, Hashable {
    /// The marketplace's categories, each with its schema; nil until they're first refreshed.
    public var categories: CategoryTree?
    /// The packages the marketplace sells.
    public var packages: [ListingPackage]
    /// The person's own listings, in every state, newest first.
    public var ownListings: [Listing]
    /// Other people's listings the person looked at lately, the latest first, up to the centre's
    /// ``ListingCenter/Policy/cachedListingLimit``.
    public var viewedListings: [Listing]
    /// The listings being written on this device, the last changed first.
    public var drafts: [ListingDraft]
    /// The offers the person made or was made, the last changed first.
    public var offers: [ListingOffer]
    /// The searches the person saved.
    public var savedSearches: [SavedSearch]
    /// The listings the person saved, the latest saved first. A save or an unsave shows here at once, while it's on
    /// its way, and goes back if the backend refuses it. One stays after its listing has gone, until the person
    /// unsaves it: ``isAvailable(_:at:lifecycle:)`` tells.
    public var savedListings: [SavedListing]
    /// The person's allowances.
    public var allowances: [Allowance]
    /// The changes on their way to the backend, and those it refused, oldest first. A change leaves once the backend
    /// applies it.
    public var writes: [ListingWrite]
    /// When each part was last refreshed from the backend; a part missing has never been.
    public var refreshDates: [Part: Date]
    /// The saved listings the backend said it no longer has, the last time each was read.
    var missingListings: Set<Listing.ID> = []
    /// When the centre last woke for a moment time changes what the snapshot shows
    /// (``nextChange(after:lifecycle:negotiation:)``), so the snapshot is new then even where nothing it holds
    /// changes, as when a placement starts or an offer's answers are first allowed; nil before it first wakes.
    var timeChangeDate: Date?

    /// Creates a snapshot.
    ///
    /// - Parameters:
    ///   - categories: The marketplace's categories; nil until they're first refreshed.
    ///   - packages: The packages the marketplace sells.
    ///   - ownListings: The person's own listings, newest first.
    ///   - viewedListings: Other people's listings the person looked at lately, the latest first.
    ///   - drafts: The listings being written on this device, the last changed first.
    ///   - offers: The offers the person made or was made, the last changed first.
    ///   - savedSearches: The searches the person saved.
    ///   - savedListings: The listings the person saved, the latest saved first.
    ///   - allowances: The person's allowances.
    ///   - writes: The changes on their way to the backend and those it refused, oldest first.
    ///   - refreshDates: When each part was last refreshed.
    public init(
        categories: CategoryTree? = nil,
        packages: [ListingPackage] = [],
        ownListings: [Listing] = [],
        viewedListings: [Listing] = [],
        drafts: [ListingDraft] = [],
        offers: [ListingOffer] = [],
        savedSearches: [SavedSearch] = [],
        savedListings: [SavedListing] = [],
        allowances: [Allowance] = [],
        writes: [ListingWrite] = [],
        refreshDates: [Part: Date] = [:]
    ) {
        self.categories = categories
        self.packages = packages
        self.ownListings = ownListings
        self.viewedListings = viewedListings
        self.drafts = drafts
        self.offers = offers
        self.savedSearches = savedSearches
        self.savedListings = savedListings
        self.allowances = allowances
        self.writes = writes
        self.refreshDates = refreshDates
    }

    /// A snapshot that holds nothing: before the centre loads what it kept, and after a data wipe.
    public static let empty = ListingsSnapshot()

    /// The listing with the identifier `id`: the person's own, or one they looked at lately; nil for neither.
    public func listing(_ id: Listing.ID) -> Listing? {
        ownListings.first { $0.id == id } ?? viewedListings.first { $0.id == id }
    }

    /// Whether the listing with the identifier `id` can still be had at `date`, as far as the snapshot knows: false
    /// once the backend said it no longer has it, or while the copy the snapshot holds is in any state but live at
    /// `date` under `lifecycle`, so a saved listing that has gone shows as unavailable until it's unsaved. A listing
    /// the snapshot holds no copy of counts as available until a read says otherwise.
    public func isAvailable(_ id: Listing.ID, at date: Date, lifecycle: ListingLifecycle = .standard) -> Bool {
        guard !missingListings.contains(id) else { return false }
        return listing(id).map { $0.state(at: date, lifecycle: lifecycle) == .live } ?? true
    }

    /// The latest change about `target` still on its way or refused; nil when there's none.
    public func write(for target: ListingWrite.Target) -> ListingWrite? {
        writes.last { $0.target == target }
    }

    /// How many of the person's own listings are in each state at `date`, with the moves time makes under `lifecycle`
    /// applied; a state none is in is left out.
    public func ownListingCounts(at date: Date, lifecycle: ListingLifecycle = .standard) -> [Listing.State: Int] {
        ownListings.reduce(into: [:]) { counts, listing in
            counts[listing.state(at: date, lifecycle: lifecycle), default: 0] += 1
        }
    }

    /// A part of a snapshot that the backend gives as a whole, which ``ListingCenter/refresh(_:)`` reads again and
    /// the centre keeps in a file of its own.
    public enum Part: String, Sendable, Hashable, Codable, CaseIterable {
        /// The categories and their schemas.
        case categories
        /// The packages the marketplace sells.
        case packages
        /// The person's own listings.
        case ownListings
        /// The offers the person made or was made.
        case offers
        /// The searches the person saved.
        case savedSearches
        /// The person's allowances.
        case allowances
        /// The listings the person saved.
        case savedListings
    }
}
