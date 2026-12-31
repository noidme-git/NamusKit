import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitMediaNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr

/// NamusKitListings' service over Nostr relays, with photos on Blossom servers, composed from the generic parts: an
/// `AreaListingService` over a NamusKitPlacesNostr `NostrAreaPostService` that writes each listing in a
/// ``ListingEventCodec``'s format, a NamusKitMediaNostr `BlossomPhotoHost` for the photos, the person's saved listings
/// as their private bookmark list, and the operator's labels, through NamusKitModerationNostr's `OperatorFeed`, as
/// decisions.
///
/// ```swift
/// let service = NostrListingService(
///     pool: pool,
///     signer: signer,
///     codec: ListingEventCodec(format: ListingEventFormat(relayLimits: limits), categories: catalogue),
///     configuration: .init(
///         relay: appRelay,
///         indexing: ListingIndexing(currencyCode: currencyCode),
///         mirrorRelays: [publicRelay]
///     ),
///     store: files,
///     photos: BlossomClient(servers: [photoServer]),
///     moderation: .init(policy: policy, feed: operatorFeed, blocks: blockList.reader),
///     log: log
/// )
/// let center = ListingCenter(service: service, account: service.owner, store: files, log: log)
/// service.register(into: &registry)        // its steps of the app's data wipe
/// ```
///
/// - **A listing** is an addressable event its owner signs, NIP-99's classified listing by default, posted in its
///   place's cells as `AreaListingService` posts it: its identifier is its address, `<kind>:<owner's key>:<key>`, the
///   key 26 characters made from the change that created it, so a create sent again after a lost answer replaces the
///   first, and its owner is the person its author's key belongs to under the service's `PersonKeys`, the key's
///   `npub` by default. Of two versions the service makes, the later one wins, however soon it follows the other: the
///   area service dates each version after the one before it, a second on when they're made in the same second. It
///   keeps those dates in memory, so its first version after a relaunch, or one made on another device, is dated by
///   the clock alone, and the last version may be dated ahead of that clock, after a burst of edits or by a clock that
///   runs ahead.
/// - **Where it goes.** Each change goes to the app's relay, whose answer decides it, and once the relay has it, to the
///   mirrors, whose answers never decide a listing's version; one the relay holds for review is in review, and isn't
///   copied. The answers mean what `NostrAreaPostService` says, and a rule that names a field of the event
///   (`[rule@field]`) is a `ListingProblem` with the part of the listing that field carries.
/// - **Searching** asks the app's relay for a search's category, its cells, and its price's bands when there are few
///   enough, a page of posts at a time, and matches each listing on the device, as `AreaListingService` searches:
///   prices and money attributes in the configuration's currency alone, so a listing priced in another matches no
///   price and comes last in price order. A listing's event carries no region code, so a search by a region that
///   isn't a geohash cell listings are filed in, of length 3 to 6, is `ListingsError.unsupported`.
/// - **Endings.** A sale publishes the listing as sold, to the app's relay and the mirrors, for the policy's sold
///   lifetime, and no deletion follows it. A deletion (NIP-09) of its address, sent when its owner deletes it, pauses
///   it or closes it without a deal, goes to the app's relay and to every relay the area service recorded, in the file
///   store, as holding a version of it, so it reaches a mirror the app has since dropped, after a relaunch too; a
///   mirror that never took the listing isn't sent it. While one that took it may take the deletion when it's sent
///   again, as when the pool defers it there for the relay's health or the relay fails, the change stands, as the
///   app's relay has the deletion, and fails as `ListingsError.serverUnavailable`, which the centre's outbox sends
///   again for that change alone: sent again, the same deletion goes to the relays still to take it, until each has
///   it or refuses it for good. The pool reaches a relay it has none for through one its `makeRelay` makes.
/// - **Photos** go to the first of the `BlossomClient`'s servers, prepared on the device first, and come off them
///   when no listing shows them any more, as `AreaListingService` says.
/// - **Saved listings** are the person's private bookmark list (NIP-51, kind 10003) on the app's relay, sealed to their
///   own key: the relay sees a list but not what's in it. A list that doesn't open is never replaced, and one holds
///   about 450 listings.
/// - **Moderation**, when the service is given its ``Moderation``: a search leaves out each listing its
///   `VisibilityPolicy` hides, for what the person blocks or what the operator removed or holds, and so does a read of
///   another person's listing; one behind the operator's warning comes with it. The coarse word the operator put on a
///   listing (NIP-32), as the `OperatorFeed` follows it and ``ListingModerationLabels`` reads it, is the listing's
///   `Listing.moderation` on the person's own listings, which all show to them, and on each listing read that shows,
///   so one the operator removed is in the removed state. A public label carries no reasons, so the decision has
///   none. The relay's answers to a change mean what they always did: one it holds for review is in review, and a
///   refusal is a `ListingsError` or a `ListingProblem`.
/// - **Reports** go through NamusKitModeration's `ReportDesk`, on a listing's `Listing.reportSubject`, over
///   NamusKitModerationNostr's `NostrReportService`: none goes through this service.
/// - **Unsupported.** Offers travel in the chat between buyer and seller, and saved searches stay on the device; with
///   allowances and packages, they're `ListingsError.unsupported`, so nothing of them goes to a relay.
///
/// It writes under "listings-nostr.saved" and "listings-nostr.moderation", and its parts under their own categories:
/// "listings.area", "places-nostr.posts", "nostr.transport", "media-nostr" and "media.photos"; each by counts, codes
/// and redacted identifiers, never a listing's words, price or place, nor a key.
public struct NostrListingService: ListingService {
    /// Where the service publishes and reads listings, in which currency, whose answers it trusts, and how it files
    /// them.
    public struct Configuration: Sendable, Hashable {
        /// The app's relay: where listings are published and read, and whose answer decides each change.
        public var relay: URL
        /// The marketplace's currency and its price bands: a search matches prices and money attributes in that
        /// currency alone, and orders by price only those priced in it, and each listing is filed under the bands its
        /// price reaches, so a search by price asks the relay for those bands.
        public var indexing: ListingIndexing
        /// Public relays each listing is copied to once the app's relay has it. A listing's deletion reaches those that
        /// took a version of it, even once they're no longer listed here.
        public var mirrorRelays: Set<URL>
        /// The answer that means the app's relay holds a listing for review rather than shows it; nil for a relay
        /// that holds none.
        public var heldAnswer: RelayReason.Pattern?
        /// How the marketplace reads and keeps listings: its pages, its listings' lifetimes and how photos are
        /// prepared.
        public var policy: AreaListingService.Policy
        /// The keys the deprecated `moderators` holds, which nothing reads.
        var unreadModerators: Set<PublicKey> = []

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - relay: The app's relay.
        ///   - indexing: The marketplace's currency and its price bands, such as
        ///     `ListingIndexing(currencyCode: "EUR")`, with `ListingIndexing`'s standard bands.
        ///   - mirrorRelays: Public relays listings are copied to; none by default.
        ///   - heldAnswer: The answer that means the app's relay holds a listing for review; by default
        ///     `restricted: held …`, the answer the relays' reason grammar gives.
        ///   - policy: How the marketplace reads and keeps listings; `AreaListingService.Policy.standard` by default.
        public init(
            relay: URL,
            indexing: ListingIndexing,
            mirrorRelays: Set<URL> = [],
            heldAnswer: RelayReason.Pattern? = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held"),
            policy: AreaListingService.Policy = .standard
        ) {
            self.relay = relay
            self.indexing = indexing
            self.mirrorRelays = mirrorRelays.subtracting([relay])
            self.heldAnswer = heldAnswer
            self.policy = policy
        }
    }

    /// The person the service posts as, the owner of every listing it posts: the one its signer's key belongs to, as
    /// the service's `PersonKeys` names them. Make the app's `ListingCenter` with it as its account, so the person's
    /// own listings are theirs to change.
    public let owner: PersonID

    /// The marketplace, over the area of listings.
    let listings: AreaListingService
    /// The area of listings over the relays, which keeps where each went.
    let posts: NostrAreaPostService<ListingEventCodec>

    /// Creates a service over a relay pool.
    ///
    /// - Parameters:
    ///   - pool: The pool, which has relays at the configuration's URLs. Made with a way to make a relay, it reaches
    ///     one it has none for, such as a mirror the app has since dropped, for a deletion; made without, each event
    ///     goes only to its relays.
    ///   - signer: The person's key, which signs their listings, saved listings and photo uploads.
    ///   - people: Who people are by their keys: the one the signer's key belongs to is the service's ``owner``, a
    ///     listing's author is its owner, and the person's own listings are those their key signed. NamusKitNostr's
    ///     neutral mapping by default, where a person's ID is their key's `npub`; an app that knows people by another
    ///     ID passes the mapping its other kits take, so each person has one ID in all of them.
    ///   - codec: How listings are written as events, and the marketplace's catalogue.
    ///   - configuration: Where listings are published and read.
    ///   - store: Where the service keeps the listings the person posted here, the events being sent, and the relays
    ///     each listing went to, so its deletion reaches them all after a relaunch: in the directories "area-listings"
    ///     and "listing-posts", apart from a `ListingCenter`'s, so the app's centre can keep its files in the same
    ///     store. Protect it as the app's other records.
    ///   - photos: The Blossom servers photos are kept on, the first of them the one they're published to; nil for a
    ///     marketplace without photos, whose uploads are unsupported.
    ///   - moderation: Which listings the person sees, and the operator's word on each, from the app's policy, the
    ///     person's blocks and the operator's feed, which the app shares with its other lists; nil, the default, for
    ///     a marketplace where every listing shows as its owner published it.
    ///   - now: Today's date, which dates changes and says what's live.
    ///   - log: Where the service and its parts write, each under its own category.
    /// - Precondition: `people` knows the person the signer's key belongs to.
    public init(
        pool: RelayPool,
        signer: some NostrSigner,
        people: PersonKeys = .npub,
        codec: ListingEventCodec,
        configuration: Configuration,
        store: some FileStore,
        photos: BlossomClient? = nil,
        moderation: Moderation? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            relays: pool, signer: signer, people: people, codec: codec, configuration: configuration, store: store,
            photos: photos, moderation: moderation, now: now, log: log
        )
    }

    /// Creates a service over any relays, such as in-memory ones in tests.
    init(
        relays: any RelayService,
        signer: some NostrSigner,
        people: PersonKeys,
        codec: ListingEventCodec,
        configuration: Configuration,
        store: some FileStore,
        photos: BlossomClient?,
        moderation: Moderation?,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        guard let owner = people.person(for: signer.publicKey) else {
            preconditionFailure("The people mapping knows no one by the signer's key, so the service has no owner.")
        }
        let posts = NostrAreaPostService(
            mapping: AreaEventMapping(codec: codec, labelNamespace: codec.format.labelNamespace, people: people),
            relays: relays,
            signing: .single(signer),
            store: store,
            directory: "listing-posts",
            configuration: .init(
                relays: [configuration.relay],
                mirrors: configuration.mirrorRelays,
                heldAnswer: configuration.heldAnswer
            ),
            now: now,
            log: log
        )
        let photoHost = photos.flatMap { client -> BlossomPhotoHost? in
            client.servers.isEmpty ? nil : BlossomPhotoHost(
                client: client, servers: client.servers, signer: signer, log: log
            )
        }
        let savedListings = SavedListingsBookmarks(
            relays: relays, relay: configuration.relay, signer: signer, codec: codec, now: now, log: log
        )
        self.owner = owner
        self.posts = posts
        listings = AreaListingService(
            owner: owner,
            area: ListingAreaPosts(area: posts),
            categories: codec.categories,
            indexing: configuration.indexing,
            photos: photoHost,
            store: store,
            listingsCarryRegionCodes: false,
            visibility: moderation?.visibility,
            moderation: moderation?.decisions(log: log),
            savedListings: savedListings,
            policy: configuration.policy,
            now: now,
            log: log
        )
    }

    /// Adds the service's steps to a data wipe: removing the listings kept here, and where each went.
    ///
    /// - Parameter registry: The registry the app builds its data wipe from.
    public func register(into registry: inout Registry) {
        listings.register(into: &registry)
        posts.register(into: &registry)
    }

    // MARK: The catalogue and reading

    /// The codec's catalogue, parents before their children.
    public func categories() async throws(ListingsError) -> [ListingCategory] {
        try await listings.categories()
    }

    /// A page of the listings that match `query`, read from the app's relay a page of posts at a time and matched on
    /// the device, as `AreaListingService` searches.
    public func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        try await listings.search(query, page: page)
    }

    /// The listing `id`, with the operator's decision on it, unless the moderation hides it from the person.
    public func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        try await listings.listing(id)
    }

    /// A page of the person's own listings, with the operator's decisions on them, all shown to the person.
    public func ownListings(page: String?) async throws(ListingsError) -> ListingResults {
        try await listings.ownListings(page: page)
    }

    /// The listings the person saved, from their private bookmark list on the app's relay.
    public func savedListings() async throws(ListingsError) -> [SavedListing] {
        try await listings.savedListings()
    }

    // MARK: Changing

    /// Publishes a photo to the photo host, prepared on the device first.
    public func upload(
        _ photo: Listing.Photo.Upload,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing.Photo {
        try await listings.upload(photo, key: key)
    }

    /// Takes a photo no listing shows off the photo host.
    public func deletePhoto(_ photo: Listing.Photo, key: ListingWrite.ID) async throws(ListingsError) {
        try await listings.deletePhoto(photo, key: key)
    }

    /// Publishes a new listing, live or in review, to the app's relay, then to the mirrors.
    public func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await listings.create(in: category, content, key: key)
    }

    /// Publishes the listing with its new content.
    public func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await listings.update(id, in: category, to: content, baseRevision: baseRevision, key: key)
    }

    /// Makes the owner's move on the listing.
    public func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await listings.apply(move, to: id, closing: closing, key: key)
    }

    /// Deletes the listing from every relay it went to, then its photos from the photo host.
    public func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await listings.delete(id, key: key)
    }

    /// Saves the listing in the person's private bookmark list, or unsaves it.
    public func setSaved(_ isSaved: Bool, for id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await listings.setSaved(isSaved, for: id, key: key)
    }
}
