import CryptoKit
import Foundation
import NamusKitCore
import NamusKitMedia
import NamusKitPlaces

/// A marketplace whose listings are posts filed in areas: a ``ListingService`` over any `AreaPostService` of listings,
/// such as one over relays, so an app needs no server of its own to hold them.
///
/// ```swift
/// let service = AreaListingService(
///     owner: me,
///     area: areaPosts,                         // an AreaPostService<Listing> that signs as `me`
///     categories: catalogue,
///     indexing: ListingIndexing(currencyCode: "EUR"),
///     photos: photoHost,                       // a PhotoHost, such as one over Blossom servers
///     store: files
/// )
/// let center = ListingCenter(service: service, account: me, store: files)
/// ```
///
/// - **A listing is a replaceable post.** Its address is its ``Listing/ID``, and its key is made from the change that
///   created it: the change's key hashed with SHA-256, its first 16 bytes written in RFC 4648's base32 alphabet in
///   lower case, unpadded, 26 characters. So a create sent again after a lost answer replaces the first. The post's
///   body is the listing as its owner publishes it, its ``Listing/id`` the post's key; a reader names it by the post's
///   address, and takes its owner, dates and revision from the post. A listing filed in an area has a coordinate:
///   the post is filed in its cells from length 3 to 6, its body places it at the centre of its cell of 6, so its
///   exact place stays on the device, its topics are its category and those above it, and its labels its price's
///   bands (``ListingIndexing``).
/// - **Searching** reads the area's pages, the area as an `AreaCover`, the category as one topic and the price as the
///   bands it reaches when there are few enough, until a page holds ``Policy/pageSize`` matches,
///   ``Policy/scanLimit`` posts were read or the area gave an empty page, and checks each listing on the device with
///   ``ListingQuery/matches(_:in:currencyCode:locale:areaTolerance:)``. A page holds every match of the posts it read,
///   so at least ``Policy/pageSize`` of them, or all there were until the scan stopped; there's no total count. A
///   region with no cells listings are filed in is read everywhere, each listing's region code checked on the device,
///   unless the area's listings keep no region code, as on relays, when its search is ``ListingsError/unsupported``.
/// - **Moves.** Pausing withdraws the post, and resuming publishes it again; closing with a deal publishes it as sold
///   for ``Policy/soldLifetime``, and closing without one withdraws it; renewing publishes it for another
///   ``Policy/lifetime``. An edit or a move keeps the date it was first posted, and an edit its expiry. Appeals go to
///   the marketplace's moderators rather than to the area, so they're ``ListingsError/unsupported`` here, and the
///   moderators' own moves ``ListingsError/notAllowed``. A withdrawal the area makes while copies of the post
///   elsewhere, such as a mirror's, may take it only later (`AreaPostError.copiesPending`) stands here at once: the
///   move or the delete is kept, and fails as ``ListingsError/serverUnavailable``, so its change is sent again, which
///   sends the withdrawal on to them whatever changes came since.
/// - **The journal.** The device keeps, in its file store, each listing its owner posted or changed here, as last
///   published or changed: the area no longer serves one paused, closed without a deal, or past its post's expiry,
///   sold or not, nor yet one held for review, so the person's own listings merge them in. Its data wipe step
///   removes the journal; the area keeps serving what it serves.
/// - **Moderation and hiding.** `hiding` keeps listings out of every search and every read, such as those an
///   operator's deny list names; `moderation` gives the marketplace's decisions on the listings read one by one and
///   on the person's own.
/// - **Errors.** What the area refuses or can't do is said as a marketplace would: a field it names as malformed is a
///   ``ListingProblem`` on that field, when it's "category", "title", "details", "price", "photos" or "locality"; a
///   post too large is a problem with the photos; a refusal by the area's rules is ``ListingsError/notAllowed``; its
///   limits, waits and sign-ins are the kit's; an area that can't be reached is
///   ``ListingsError/networkUnavailable``, and a withdrawal other copies are still to take
///   ``ListingsError/serverUnavailable``, which the centre's outbox waits on for that change alone.
/// - **Photos** go to the `PhotoHost` it's given, where anyone with their address can fetch them, so the service
///   prepares each itself first, with NamusKitMedia's `PhotoProcessor` and ``Policy/photoSettings``: upright,
///   downscaled, re-encoded and stripped of all metadata, location included, with a thumbnail beside it. The host
///   gets only what the service prepared, whatever bytes the app passed in. The journal keeps each copy uploaded here,
///   under its upload's key and its photo's identifier, so an upload sent again gets its first answer. A photo comes
///   off the host when nothing shows it any more: once deleted; once its listing drops it and the area may serve no
///   older version that shows it, as when the area takes the edit that drops it; and once its listing is deleted.
///   While the area holds such an edit for review, or still serves a listing the marketplace rejected, the version it
///   serves still shows the photo, which stays until a later change leaves the area serving no older version. A copy
///   the host doesn't take down waits in the journal, and is tried again with a later upload, photo deletion or change
///   to a listing once its wait is over: a minute after the first failure, twice as long after each one after, up to
///   a day. One the host refuses five times is given up, and stays on the host. Only the copies uploaded on this
///   device can come off the host from it, and neither one that another of the owner's listings kept here still
///   shows, nor a file another copy kept here shares. A file never comes off the host while an upload publishes it:
///   an upload of a file being taken down waits for the takedown, then publishes it again, and a photo deleted while
///   another call publishes or takes down its file waits for that call. With no host, uploads and photo deletions are
///   ``ListingsError/unsupported``.
/// - **Saved listings** go through the ``SavedListingsSync`` it's given, such as a private list on relays, so they
///   follow the person to their other devices; with none they're ``ListingsError/unsupported``, and the centre keeps
///   them on the device.
///
/// Offers travel in the conversation about a listing, not here; options load from the schema; saved searches stay on
/// the device, with the centre; and there are no packages, allowances or reports: those parts are
/// ``ListingsError/unsupported``.
///
/// It logs under "listings.area" by counts, sizes, cases and redacted identifiers: never a listing's words, price,
/// place or owner, nor a photo's address or hash. The `PhotoProcessor` it prepares photos with writes under
/// "media.photos" to the same log.
public actor AreaListingService: ListingService {
    /// How a marketplace of area posts reads and keeps its listings.
    public struct Policy: Sendable, Hashable {
        /// The fewest matches a page of results holds, unless the scan limit is reached first.
        public var pageSize: Int
        /// The most posts read for one page of results.
        public var scanLimit: Int
        /// The most cells a search's area is covered with (`AreaCover`).
        public var cellBudget: Int
        /// How long a listing stays up once it's posted or renewed.
        public var lifetime: Duration
        /// How long a listing stays up, marked sold, once it's closed with a deal.
        public var soldLifetime: Duration
        /// How far beyond a search's radius a listing may be, since a post's place is only as fine as its cell.
        public var areaTolerance: Distance
        /// How each photo is prepared before it goes to the photo host. A host publishes only a photo prepared with
        /// `MetadataPolicy.removeAll`, so settings that keep any metadata have every upload refused.
        public var photoSettings: PhotoSettings

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - pageSize: The fewest matches a page holds; 20 by default.
        ///   - scanLimit: The most posts read for one page; 300 by default.
        ///   - cellBudget: The most cells a search's area is covered with; `AreaCover.defaultBudget` by default.
        ///   - lifetime: How long a listing stays up once posted or renewed; 30 days by default.
        ///   - soldLifetime: How long a sold listing stays up; 7 days by default.
        ///   - areaTolerance: How far beyond a radius a listing may be; 700 m by default, a length-6 cell's
        ///     half-diagonal.
        ///   - photoSettings: How each photo is prepared; by default 1,600 pixels on the longer side as JPEG at 0.8,
        ///     500,000 bytes at most, no metadata, and a 400-pixel thumbnail.
        public init(
            pageSize: Int = 20,
            scanLimit: Int = 300,
            cellBudget: Int = AreaCover.defaultBudget,
            lifetime: Duration = .seconds(30 * 86_400),
            soldLifetime: Duration = .seconds(7 * 86_400),
            areaTolerance: Distance = .meters(700),
            photoSettings: PhotoSettings = PhotoSettings(
                maximumDimension: 1_600,
                encoding: .jpeg(quality: 0.8),
                maximumByteCount: 500_000,
                metadata: .removeAll,
                thumbnailDimension: 400,
                includesPlaceholder: false
            )
        ) {
            self.pageSize = pageSize
            self.scanLimit = scanLimit
            self.cellBudget = cellBudget
            self.lifetime = lifetime
            self.soldLifetime = soldLifetime
            self.areaTolerance = areaTolerance
            self.photoSettings = photoSettings
        }

        /// The policy a marketplace uses unless it chooses its own: the defaults above.
        public static let standard = Policy()
    }

    /// The person the service posts as, who is the area's signer.
    let owner: PersonID
    /// Where the listings are posted and read.
    let area: any AreaPostService<Listing>
    /// The marketplace's catalogue.
    let tree: CategoryTree
    /// How listings are filed as topics and labels.
    let indexing: ListingIndexing
    /// The listings posted or changed here.
    let journal: Journal
    /// The cells of a region a search names.
    let regions: @Sendable (String) -> AreaCover?
    /// Whether the area's listings keep their region codes, so the device can check a listing's region.
    let listingsCarryRegionCodes: Bool
    /// Whether a listing is kept out of the results.
    let hiding: @Sendable (Listing) -> Bool
    /// The marketplace's decisions on listings.
    let moderation: (@Sendable (Set<Listing.ID>) async -> [Listing.ID: ListingModeration])?
    /// Where the person's saved listings are kept; nil when the device keeps them.
    let savedListingsSync: (any SavedListingsSync)?
    /// Where photos are published; nil when the service keeps none.
    let photos: (any PhotoHost)?
    /// What prepares each photo before it's published.
    let processor: PhotoProcessor
    let policy: Policy
    let now: @Sendable () -> Date
    let log: Log
    /// How many data wipes it has made, so a change the area answers after one keeps nothing.
    var wipeCount = 0
    /// The photo host's files that the calls under way publish or take down.
    var fileClaims = FileClaims()

    /// Creates a marketplace of area posts.
    ///
    /// - Parameters:
    ///   - owner: The person the service posts as, who must be `area`'s signer: the owner of the listings it posts.
    ///   - area: Where listings are posted and read, signing as `owner`.
    ///   - categories: The marketplace's catalogue, every category's identifier a slug so it can be a topic.
    ///   - indexing: How listings are filed as topics and labels, in the marketplace's currency.
    ///   - photos: Where listings' photos are published once the service has prepared them; nil, the default, for a
    ///     marketplace with no photo host, whose uploads are ``ListingsError/unsupported``.
    ///   - store: Where the journal is kept.
    ///   - directory: The journal's directory in `store`; "area-listings" by default.
    ///   - regions: The cells of a region a search names by its code, or nil to search everywhere and check each
    ///     listing's region on the device; by default a geohash's text is its one cell
    ///     (``ListingIndexing/cells(ofRegion:)``). A search reads only those of a region's cells that listings are
    ///     filed in, of length 3 to 6.
    ///   - listingsCarryRegionCodes: Whether the area's listings keep their region codes; true by default. When false,
    ///     a search by a region with no cells listings are filed in is ``ListingsError/unsupported``.
    ///   - hiding: Whether a listing is kept out of every search and read; none is by default.
    ///   - moderation: The marketplace's decisions on the listings with these identifiers; nil for none.
    ///   - savedListings: Where the person's saved listings are kept, across their devices; nil, the default, leaves
    ///     them to the device.
    ///   - policy: How listings are read and kept; ``Policy/standard`` by default.
    ///   - now: The date its changes and reads go by.
    ///   - log: Where to write what happens, under "listings.area".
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
        hiding: @escaping @Sendable (Listing) -> Bool = { _ in false },
        moderation: (@Sendable (Set<Listing.ID>) async -> [Listing.ID: ListingModeration])? = nil,
        savedListings: (any SavedListingsSync)? = nil,
        policy: Policy = .standard,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.processor = PhotoProcessor(log: log)
        var log = log
        log.category = "listings.area"
        self.owner = owner
        self.area = area
        self.tree = categories
        self.indexing = indexing
        self.journal = Journal(store: store, directory: directory)
        self.regions = regions
        self.listingsCarryRegionCodes = listingsCarryRegionCodes
        self.hiding = hiding
        self.moderation = moderation
        self.savedListingsSync = savedListings
        self.photos = photos
        self.policy = policy
        self.now = now
        self.log = log
    }

    // MARK: The catalogue

    /// The categories it was given, parents before their children.
    public func categories() async throws(ListingsError) -> [ListingCategory] {
        tree.categories
    }

    // MARK: Saved listings

    /// The listings the person saved, as the sync it was given keeps them.
    ///
    /// - Throws: ``ListingsError/unsupported`` when it was given none, and as the sync answers.
    public func savedListings() async throws(ListingsError) -> [SavedListing] {
        guard let savedListingsSync else { throw .unsupported }
        do {
            let saved = try await savedListingsSync.savedListings()
            log.debug("Read \(saved.count) saved listings")
            return saved
        } catch {
            log.warning("Couldn't read the saved listings: \(error)")
            throw error
        }
    }

    /// Saves the listing, or unsaves it, through the sync it was given.
    ///
    /// - Throws: ``ListingsError/unsupported`` when it was given none, and as the sync answers.
    public func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        guard let savedListingsSync else { throw .unsupported }
        let change = isSaved ? "save" : "unsave"
        do {
            try await savedListingsSync.setSaved(isSaved, for: id, key: key)
            log.info("Made the \(public: change) of \(redacted: id)")
        } catch {
            log.warning("Couldn't make the \(public: change) of \(redacted: id): \(error)")
            throw error
        }
    }
}

// MARK: Posts and listings

extension AreaListingService {
    /// The post's key for the listing the change `write` creates: SHA-256 of the change's key, its first 16 bytes in
    /// RFC 4648's base32 alphabet in lower case, unpadded.
    static func postKey(for write: ListingWrite.ID) -> AreaPost<Listing>.Key {
        let bytes = Array(SHA256.hash(data: Data(write.rawValue.utf8)).prefix(16))
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz234567")
        var text = ""
        var buffer = 0
        var bitCount = 0
        for byte in bytes {
            buffer = buffer << 8 | Int(byte)
            bitCount += 8
            while bitCount >= 5 {
                bitCount -= 5
                text.append(alphabet[buffer >> bitCount & 31])
            }
        }
        if bitCount > 0 {
            text.append(alphabet[buffer << (5 - bitCount) & 31])
        }
        return Self.identifier(text)
    }

    /// The area's write key for the change `write`: the same text, so the area answers the change once.
    static func writeKey(for write: ListingWrite.ID) -> AreaPost<Listing>.WriteKey {
        identifier(write.rawValue)
    }

    /// The address of the listing `id`.
    static func address(of id: Listing.ID) -> AreaPost<Listing>.Address {
        identifier(id.rawValue)
    }

    /// The identifier whose text is `text`, which the kit's identifiers all take: 1 to 128 bytes of UTF-8.
    static func identifier<Value: RawRepresentable<String>>(_ text: String) -> Value {
        guard let value = Value(rawValue: text) else {
            preconditionFailure("Every identifier here takes 1 to 128 bytes of UTF-8.")
        }
        return value
    }

    /// The listing `post` holds, as a reader sees it: named by the post's address, by its author, dated and revised
    /// by the post, live, or closed when its owner sold it. Only what its owner writes comes from the body; nil for a
    /// post that isn't replaceable, which isn't a listing.
    func listing(from post: AreaPost<Listing>) -> Listing? {
        guard let address = post.address else { return nil }
        let body = post.body
        let isSold = body.closing?.outcome == .completed
        return Listing(
            id: Self.identifier(address.rawValue),
            owner: post.author,
            categoryID: body.categoryID,
            content: body.content,
            state: isSold ? .closed : .live,
            postedDate: body.postedDate ?? post.creationDate,
            modificationDate: post.creationDate,
            expirationDate: post.expirationDate,
            closing: isSold ? body.closing : nil,
            revision: post.id.rawValue
        )
    }

    /// The listings with the marketplace's decisions on them: each with its decision, and rejected or removed when
    /// the decision says so. Any other outcome leaves the listing's state as the area serves it.
    func moderated(_ listings: [Listing]) async -> [Listing] {
        guard let moderation, !listings.isEmpty else { return listings }
        let decisions = await moderation(Set(listings.map(\.id)))
        return listings.map { listing in
            guard let decided = decisions[listing.id] else { return listing }
            var listing = listing
            listing.moderation = decided
            switch decided.decision.outcome {
            case .rejected: listing.state = .rejected
            case .removed: listing.state = .removed
            case .approved, .restricted, .amended, .reinstated, .dismissed: break
            }
            return listing
        }
    }

    /// What `work` gives, its area's error mapped onto the kit's and logged by its case.
    func asking<Value>(
        _ what: StaticString,
        _ work: () async throws(AreaPostError) -> Value
    ) async throws(ListingsError) -> Value {
        do {
            return try await work()
        } catch {
            let mapped = Self.error(error)
            log.warning("The area couldn't \(public: what): \(mapped)")
            throw mapped
        }
    }

    /// The kit's error for the area's: what the area refused or couldn't do, said as a marketplace would.
    static func error(_ error: AreaPostError) -> ListingsError {
        switch error {
        case .invalid(let field):
            .invalid(field.flatMap(Self.field(named:)).map { field in
                [ListingProblem(field, .rejected(code: "invalid", message: nil))]
            } ?? [])
        case .refused: .notAllowed
        case .limitReached: .limitReached
        case .rateLimited(let retryAfter): .rateLimited(retryAfter: retryAfter)
        case .unauthorized: .unauthorized
        case .unavailable: .networkUnavailable
        case .copiesPending: .serverUnavailable
        case .tooLarge: .invalid([ListingProblem(.photos, .rejected(code: "too-large", message: nil))])
        case .malformed: .malformed
        case .unsupported: .unexpected
        }
    }

    /// The field of a listing the area names by `name`; nil for a name that's no field of one.
    private static func field(named name: String) -> ListingField? {
        switch name {
        case "category": .category
        case "title": .title
        case "details": .details
        case "price": .price
        case "photos": .photos
        case "locality": .locality
        default: nil
        }
    }
}
