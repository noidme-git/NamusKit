import Foundation
import NamusKitListings
import NamusKitNostr

// The moderators' keys a configuration took in 0.1.0, kept for one minor: the operator's labels are read through
// NamusKitModerationNostr's `OperatorFeed` now, given to the service in its `Moderation`.
extension NostrListingService.Configuration {
    /// The keys of the app's moderators, which nothing reads any more: the operator's labels come through the
    /// `OperatorFeed` in the service's ``NostrListingService/Moderation``.
    @available(*, deprecated, message: "Pin the operator's keys in an OperatorFeed passed in the service's moderation.")
    public var moderators: Set<PublicKey> {
        get { unreadModerators }
        set { unreadModerators = newValue }
    }

    /// Creates a configuration that keeps the moderators' keys, which nothing reads any more.
    ///
    /// - Parameters:
    ///   - relay: The app's relay.
    ///   - indexing: The marketplace's currency and its price bands.
    ///   - mirrorRelays: Public relays listings are copied to; none by default.
    ///   - moderators: The keys of the app's moderators, kept and never read.
    ///   - heldAnswer: The answer that means the app's relay holds a listing for review.
    ///   - policy: How the marketplace reads and keeps listings.
    @available(*, deprecated, message: "Pin the operator's keys in an OperatorFeed passed in the service's moderation.")
    public init(
        relay: URL,
        indexing: ListingIndexing,
        mirrorRelays: Set<URL> = [],
        moderators: Set<PublicKey>,
        heldAnswer: RelayReason.Pattern? = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held"),
        policy: AreaListingService.Policy = .standard
    ) {
        self.init(relay: relay, indexing: indexing, mirrorRelays: mirrorRelays, heldAnswer: heldAnswer, policy: policy)
        unreadModerators = moderators
    }
}
