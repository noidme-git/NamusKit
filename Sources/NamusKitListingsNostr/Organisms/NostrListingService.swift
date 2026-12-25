import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr

/// NamusKitListings' service over Nostr relays, with photos on Blossom hosts: listings are addressable events their
/// owners sign, in a ``ListingEventCodec``'s format, published to the app's relay and copied to public ones.
///
/// **Once each.** An event's identifier is its key on the relays: the service signs one event for each change's key
/// and sends that same event whenever the change is sent again, for its latest 256 changes, so a relay's `duplicate:`
/// answer means it's done; only a refusal that won't pass when sent again lets the next attempt sign afresh. A
/// listing's identifier is its address, made from the key that created it, so a create sent again after a relaunch
/// replaces the first rather than making a second.
///
/// **The newest wins.** Of two versions of a listing, the one with the later `created_at` wins: a listing's revision is
/// that date in seconds, a change is dated at least a second after the version it changes, and a late edit isn't
/// refused, so ``ListingsError/conflict`` never comes.
///
/// **The relay's answers.** The app's relay's answer to a change decides it; the mirrors' answers never do, and a
/// listing goes to them only once the app's relay shows it:
///
/// | The relay's answer | The change |
/// |---|---|
/// | OK, or `duplicate:` either way | done |
/// | a reason that starts with ``Configuration/heldReasonPrefix`` | done, and the listing is in review |
/// | `rate-limited:` | ``ListingsError/rateLimited(retryAfter:)``, sent again later |
/// | `auth-required:` | ``ListingsError/unauthorized`` |
/// | `error:`, or no answer in time | ``ListingsError/serverUnavailable`` |
/// | the connection failed | ``ListingsError/networkUnavailable`` |
/// | `restricted:`, `blocked:`, `invalid:`, `pow:` or any other refusal | ``ListingsError/notAllowed`` |
/// | none, as the pool deferred it for the relay's health | ``ListingsError/serverUnavailable`` |
///
/// **Where each listing went.** The relays that may hold a version of each of the person's listings, those that took
/// it, said they had it already or didn't answer in time, are recorded by its address in the service's file store, so
/// its deletion reaches each of them, even a mirror the app has since dropped, and goes on after a relaunch.
///
/// **Endings.** A deleted listing goes with a NIP-09 deletion of its address and its latest version, with its kind,
/// sent to every relay recorded for it and every relay listed now. A sold listing first goes to all of them as sold,
/// with its expiry brought within the format's ``ListingEventFormat/soldLifetime``, so a relay that ignores deletions
/// shows it sold, and then its deletion goes to them all. The app's relay's answer to a deletion decides it as it
/// decides any change; while another relay that might take it when it's sent again hasn't, or the pool deferred it at
/// one for its health, the change fails with ``ListingsError/serverUnavailable``, and sending it again sends the same
/// deletion to those relays alone, even after a relaunch. A relay nothing reaches, with no relay for it in the pool and
/// none made, is left out, and so is one other than the app's that refuses the deletion for good, so neither fails the
/// change.
///
/// **Photos.** Each photo goes to the first photo host as it's added, with an authorization (kind 24242) signed for
/// that one upload, and only to the hosts the service's `BlossomClient` lists. A photo removed before any listing
/// shows it is deleted with an authorization of its own. Once the app's relay has taken a deleted listing's deletion,
/// its photos are deleted from the photo host the same way, so copies on relays that ignore deletions lose them too;
/// while one is left, the change fails as the host's failure says, and sending it again deletes only what's left. A
/// photo whose blob another of the person's listings on the app's relay shows stays. A sold listing keeps its photos
/// for its sold copy.
///
/// **Moderation.** The newest label (NIP-32) the app's moderators signed about a listing is its
/// ``Listing/moderation``, and a listing they rejected or removed is in that state, whatever its owner published.
///
/// **Reads.** Listings are read from the app's relay, newest first, a page at a time. A search asks the relay for the
/// category and, for an area around a point, the geohash cells that cover it at the longest length the format tags
/// that needs no more than 49 cells; the rest of the query, its words, attributes, price and distance, is matched on
/// the device, so a page may hold fewer listings than it read. Results are in the query's order within each page.
///
/// **Saved listings.** The person's saved listings are their private bookmark list (NIP-51, kind 10003) on the app's
/// relay: each listing's address in an `a` tag, with the date it was saved as the tag's fourth field, sealed to their
/// own key through the signer, so the relay and everyone else see a list but not what's in it. Each change reads the
/// newest list and writes one dated after it, keeping what the list holds beside the kit's listings, such as notes
/// another app saved; a list that doesn't open is never replaced. One list holds about 450 listings, as much as a
/// NIP-44 payload seals; past that a save is ``ListingsError/limitReached``.
///
/// **Unsupported.** Offers travel in the chat between buyer and seller, as the chat kits' offer part, and saved
/// searches stay on the phone, which checks them for new listings when the app refreshes: the service answers
/// ``ListingsError/unsupported`` for both, so nothing of them goes to a relay. Reports, allowances and packages are
/// unsupported too: their parts of the marketplace stay empty.
public actor NostrListingService: ListingService {
    /// Where the service publishes and reads listings, whose answers it trusts, and how it pages.
    public struct Configuration: Sendable, Hashable {
        /// The app's relay: where listings are published and read, and whose answer decides each change.
        public var relay: URL
        /// Public relays each listing is copied to once the app's relay shows it, and each deletion is sent to.
        public var mirrorRelays: Set<URL>
        /// The keys of the app's moderators, whose labels are listings' decisions.
        public var moderators: Set<PublicKey>
        /// How the app's relay starts its answer to a listing it holds for review rather than shows, matched without
        /// regard to case; empty for a relay that holds none.
        public var heldReasonPrefix: String
        /// How many events a page reads.
        public var pageSize: Int
        /// The marketplace's lifecycle, which says the owner's moves.
        public var lifecycle: ListingLifecycle

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - relay: The app's relay.
        ///   - mirrorRelays: Public relays listings are copied to; none by default.
        ///   - moderators: The keys of the app's moderators; none by default.
        ///   - heldReasonPrefix: How the app's relay starts its answer to a listing it holds for review;
        ///     "restricted: held" by default.
        ///   - pageSize: How many events a page reads, at least 1; 50 by default.
        ///   - lifecycle: The marketplace's lifecycle; the standard one by default.
        public init(
            relay: URL,
            mirrorRelays: Set<URL> = [],
            moderators: Set<PublicKey> = [],
            heldReasonPrefix: String = "restricted: held",
            pageSize: Int = 50,
            lifecycle: ListingLifecycle = .standard
        ) {
            self.relay = relay
            self.mirrorRelays = mirrorRelays.subtracting([relay])
            self.moderators = moderators
            self.heldReasonPrefix = heldReasonPrefix
            self.pageSize = max(1, pageSize)
            self.lifecycle = lifecycle
        }
    }

    /// The most cells an area search asks the relay for.
    static let maximumAreaCells = 49

    let relays: any ListingRelays
    let signer: any NostrSigner
    let codec: ListingEventCodec
    let configuration: Configuration
    let photos: BlossomClient?
    /// Where each listing went, by its address.
    let records: RelayRecords
    let now: @Sendable () -> Date
    let log: Log
    /// The event signed for each of the latest changes, so a change sent again sends the same event.
    var signedChanges = SignedChanges(capacity: NostrListingService.maximumSignedChanges)
    /// Whether a change to the saved listings is under way: the others wait their turn, in order, so each reads the
    /// list the one before it wrote.
    var isChangingSavedListings = false
    var waitingSavedListingChanges: [CheckedContinuation<Void, Never>] = []

    /// How many changes' events the service remembers.
    static let maximumSignedChanges = 256

    /// Creates a service over a relay pool.
    ///
    /// - Parameters:
    ///   - pool: The pool, which has relays at the configuration's URLs.
    ///   - makeRelay: Makes a relay for a URL the pool has none for, such as a mirror the app has since dropped, for
    ///     one deletion: the app makes it as it makes the pool's, on its own network route. Nil by default, which
    ///     sends deletions only to the pool's relays.
    ///   - signer: The person's key, which signs their listings and photo uploads.
    ///   - codec: How listings are written as events, and the marketplace's catalogue.
    ///   - configuration: Where listings are published and read.
    ///   - store: Where the service records the relays each of the person's listings went to, in its directory
    ///     "listing-relays", so a deletion reaches them all after a relaunch. Protect it as the app's other records.
    ///   - photos: The Blossom hosts photos are kept on; nil for a marketplace without photos, whose uploads are
    ///     unsupported.
    ///   - now: Today's date, which dates changes and says what's live.
    ///   - log: Where the service logs, under "listings-nostr", each change and read and what fails: counts, the
    ///     relays' codes and redacted identifiers, never a listing's words, a place or a key.
    public init(
        pool: RelayPool,
        makeRelay: (@Sendable (URL) -> Relay)? = nil,
        signer: some NostrSigner,
        codec: ListingEventCodec,
        configuration: Configuration,
        store: some FileStore,
        photos: BlossomClient? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            relays: PoolRelays(pool: pool, makeRelay: makeRelay), signer: signer, codec: codec,
            configuration: configuration, store: store, photos: photos, now: now, log: log
        )
    }

    init(
        relays: some ListingRelays,
        signer: some NostrSigner,
        codec: ListingEventCodec,
        configuration: Configuration,
        store: some FileStore,
        photos: BlossomClient?,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        self.relays = relays
        self.signer = signer
        self.codec = codec
        self.configuration = configuration
        records = RelayRecords(store: store, directory: "listing-relays")
        self.photos = photos
        self.now = now
        var log = log
        log.category = "listings-nostr"
        self.log = log
    }

    // MARK: The catalogue

    /// The codec's catalogue.
    public func categories() async throws(ListingsError) -> [ListingCategory] {
        codec.categories.categories
    }
}
