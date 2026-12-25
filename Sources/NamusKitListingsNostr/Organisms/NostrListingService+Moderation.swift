import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitModeration
import NamusKitModerationNostr

extension NostrListingService {
    /// Which listings the person sees, and the operator's word on each: NamusKitModeration's `VisibilityPolicy`, over
    /// what the person blocks and the operator's labels and removals, as NamusKitModerationNostr's `OperatorFeed`
    /// follows them, so the marketplace hides what every other list in the app hides.
    ///
    /// ```swift
    /// let feed = OperatorFeed(
    ///     pool: pool, operators: operatorKeys, namespace: "example.moderation", keys: .npub, store: files
    /// )
    /// let moderation = NostrListingService.Moderation(
    ///     policy: VisibilityPolicy(operators: feed.issuers, namespace: "example.moderation"),
    ///     feed: feed,
    ///     blocks: blockList.reader
    /// )
    /// ```
    ///
    /// The app makes one feed and one policy and shares them with its other lists: it starts the feed, follows the
    /// listings it shows, the person's own among them, as their `Listing.reportSubject`, and reads them again when the
    /// feed's labels change. The service only reads the feed.
    ///
    /// - **Seen.** A search leaves out each listing the policy hides, such as one the person blocked the owner of, or
    ///   one the operator removed or holds, and a read of another person's listing by its identifier finds none of
    ///   them; one behind the operator's warning comes with it in `Listing.warning`. The person's own listings all show
    ///   to them, read by identifier too, with no warning before them.
    /// - **Decided.** The coarse word the operator put on a listing the feed follows is the listing's
    ///   `Listing.moderation`, as ``ListingModerationLabels`` reads it in the policy's namespace from the policy's
    ///   operators, on the person's own listings and each listing read that shows: a removal takes the listing down,
    ///   so it's in the removed state; held and a warning restrict it. A public label carries no reasons, so the
    ///   decision has none. The service logs how many listings had a decision under "listings-nostr.moderation".
    public struct Moderation: Sendable {
        /// What hides a listing and what puts a warning before it, and whose labels count, in which namespace: the
        /// operators, as the feed names its labels' issuer, and the namespace the operator's configuration names.
        public var policy: VisibilityPolicy
        /// The operator's labels and removals; nil for a marketplace without an operator, whose listings have no
        /// decisions and are hidden only by what the person blocks.
        public var feed: OperatorFeed?
        /// What the person blocks, such as their `BlockList`'s reader; nil for an app where people block nothing.
        public var blocks: BlockList.Reader?

        /// Creates the moderation of a marketplace.
        ///
        /// - Parameters:
        ///   - policy: What hides a listing and what warns about it, and whose labels count, in which namespace.
        ///   - feed: The operator's labels and removals; nil, the default, for a marketplace without an operator.
        ///   - blocks: What the person blocks; nil, the default, for an app where people block nothing.
        public init(policy: VisibilityPolicy, feed: OperatorFeed? = nil, blocks: BlockList.Reader? = nil) {
            self.policy = policy
            self.feed = feed
            self.blocks = blocks
        }
    }
}

extension NostrListingService.Moderation {
    /// Which listings the person sees: the policy, over their blocks, and the feed's deny list and labels.
    var visibility: ListingVisibility {
        guard let feed else { return ListingVisibility(policy: policy, blocks: blocks) }
        return ListingVisibility(
            policy: policy,
            blocks: blocks,
            denyList: { await feed.denyList },
            labels: { subject in await feed.labels(for: subject) }
        )
    }

    /// The operator's decisions on listings, from the feed's labels on those it follows, writing to `log` under
    /// "listings-nostr.moderation" how many listings have one; nil without a feed.
    func decisions(log: Log) -> (@Sendable (Set<Listing.ID>) async -> [Listing.ID: ListingModeration])? {
        guard let feed else { return nil }
        let labels = ListingModerationLabels(operators: policy.operators, namespace: policy.namespace)
        var log = log
        log.category = "listings-nostr.moderation"
        return { [log] ids in
            var decisions: [Listing.ID: ListingModeration] = [:]
            for id in ids {
                guard let subject = ContentID(rawValue: id.rawValue) else { continue }
                decisions[id] = labels.moderation(of: id, from: await feed.labels(for: .item(subject, owner: nil)))
            }
            log.debug("Read the operator's decisions on \(decisions.count) of \(ids.count) listing(s)")
            return decisions
        }
    }
}
