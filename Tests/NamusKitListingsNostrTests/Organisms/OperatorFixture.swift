import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitModeration
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting

/// The marketplace's operator, for the service's suites: its labels kept on a relay played for a real pool, followed by
/// an operator feed with the sample moderator's key pinned, in the operator's namespace, on the marketplace's clock and
/// in its store, and the policy that takes them.
struct OperatorFixture {
    /// The namespace the operator labels in, as its configuration names it.
    static let namespace = "example.moderation"

    /// The policy that takes the sample moderator's labels in the operator's namespace, and hides and warns as
    /// NamusKitModeration does by default.
    static var policy: VisibilityPolicy {
        VisibilityPolicy(operators: [Samples.person(Samples.moderator)], namespace: namespace)
    }

    let relay: PlayedRelay
    let pool: RelayPool
    let feed: OperatorFeed

    /// The operator of `market`, whose relay keeps `labels`.
    init(market: Marketplace, labels: [Event]) async {
        let relay = PlayedRelay(url: Marketplace.appURL, clock: market.clock)
        for label in labels {
            await relay.keep(label)
        }
        self.relay = relay
        pool = RelayPool(relays: [relay.relay], clock: market.clock, now: { Samples.now })
        feed = OperatorFeed(
            pool: pool,
            operators: [Samples.moderator.publicKey],
            namespace: Self.namespace,
            keys: .npub,
            store: market.store,
            clock: market.clock,
            now: { Samples.now }
        )
    }

    /// The service's moderation: the policy over the operator's feed.
    var moderation: NostrListingService.Moderation {
        NostrListingService.Moderation(policy: Self.policy, feed: feed)
    }

    /// Starts the pool, with the relay serving it, and the feed following `subjects`; gives the relay's serving, which
    /// ``stop(_:)`` ends.
    func start(following subjects: Set<ReportSubject>) async -> Task<Void, any Error> {
        let serving = Task { [relay] in try await relay.serve() }
        await pool.start()
        await relay.waitUntilOpen()
        await feed.follow(subjects)
        await feed.start()
        return serving
    }

    /// Stops the feed, the pool and the relay's `serving`.
    func stop(_ serving: Task<Void, any Error>) async {
        await feed.stop()
        await pool.stop()
        serving.cancel()
    }

    /// The operator's label `value` on the listing `id`, in `namespace`, signed by `key` `age` seconds before the
    /// samples' moment, with `reason` beside it as its comment and a reason tag, which no reader may take as the
    /// operator's reason.
    static func label(
        _ value: String,
        on id: Listing.ID,
        in namespace: String = Self.namespace,
        saying reason: String = "Prohibited item",
        by key: PrivateKey = Samples.moderator,
        age: TimeInterval = 60
    ) throws -> Event {
        guard let address = Event.Address(tagValue: id.rawValue) else {
            preconditionFailure("A listing's identifier is its address.")
        }
        return try LabelEvent(
            labels: [LabelEvent.Label(namespace: namespace, value: value)],
            targets: [.address(address)],
            comment: reason,
            tags: [Event.Tag("reason", ["prohibited", reason])]
        )
        .unsigned(author: key.publicKey, createdAt: Samples.now.addingTimeInterval(-age))
        .signed(with: key)
    }
}
