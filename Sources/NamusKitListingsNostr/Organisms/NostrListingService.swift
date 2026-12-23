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
///
/// **Endings and moderation.** A deleted listing goes with a NIP-09 deletion of its address and its latest version,
/// sent to the app's relay and every mirror. The newest label (NIP-32) the app's moderators signed about a listing is
/// its ``Listing/moderation``, and a listing they rejected or removed is in that state, whatever its owner published.
///
/// **Reads.** Listings are read from the app's relay, newest first, a page at a time. A search asks the relay for the
/// category and, for an area around a point, the geohash cells that cover it at the longest length the format tags
/// that needs no more than 49 cells; the rest of the query, its words, attributes, price and distance, is matched on
/// the device, so a page may hold fewer listings than it read. Results are in the query's order within each page.
///
/// Offers, saved searches, saved listings, reports, allowances and packages are unsupported: their parts of the
/// marketplace stay empty.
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
    let signer: any EventSigner
    let codec: ListingEventCodec
    let configuration: Configuration
    let photos: BlossomClient?
    let now: @Sendable () -> Date
    let log: Log
    /// The event signed for each of the latest changes, so a change sent again sends the same event.
    var signedChanges = SignedChanges(capacity: NostrListingService.maximumSignedChanges)

    /// How many changes' events the service remembers.
    static let maximumSignedChanges = 256

    /// Creates a service over a relay pool.
    ///
    /// - Parameters:
    ///   - pool: The pool, which has relays at the configuration's URLs.
    ///   - signer: The person's key, which signs their listings and photo uploads.
    ///   - codec: How listings are written as events, and the marketplace's catalogue.
    ///   - configuration: Where listings are published and read.
    ///   - photos: The Blossom hosts photos are kept on; nil for a marketplace without photos, whose uploads are
    ///     unsupported.
    ///   - now: Today's date, which dates changes and says what's live.
    ///   - log: Where the service logs, under "listings.nostr", each change and read and what fails: counts, the
    ///     relays' codes and redacted identifiers, never a listing's words, a place or a key.
    public init(
        pool: RelayPool,
        signer: some EventSigner,
        codec: ListingEventCodec,
        configuration: Configuration,
        photos: BlossomClient? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            relays: PoolRelays(pool: pool), signer: signer, codec: codec, configuration: configuration,
            photos: photos, now: now, log: log
        )
    }

    init(
        relays: some ListingRelays,
        signer: some EventSigner,
        codec: ListingEventCodec,
        configuration: Configuration,
        photos: BlossomClient?,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        self.relays = relays
        self.signer = signer
        self.codec = codec
        self.configuration = configuration
        self.photos = photos
        self.now = now
        var log = log
        log.category = "listings.nostr"
        self.log = log
    }

    // MARK: The catalogue

    /// The codec's catalogue.
    public func categories() async throws(ListingsError) -> [ListingCategory] {
        codec.categories.categories
    }
}
