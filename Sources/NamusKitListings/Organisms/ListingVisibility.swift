import NamusKitCore
import NamusKitModeration

/// Which listings a person sees: NamusKitModeration's `VisibilityPolicy` decides each listing as its
/// ``Listing/reportSubject``, from what the person blocks and what the operator denies and labels, so a marketplace
/// hides what every other list in the app hides.
///
/// ```swift
/// let visibility = ListingVisibility(
///     policy: VisibilityPolicy(operators: feed.issuers, namespace: "example.moderation"),
///     blocks: blockList.reader,
///     denyList: { await feed.denyList },
///     labels: { subject in await feed.labels(for: subject) }
/// )
/// let service = AreaListingService(
///     owner: me, area: areaPosts, categories: catalogue, indexing: indexing, store: files, visibility: visibility
/// )
/// ```
///
/// A listing's title and details are the text matched against the words and topics the person blocked. A listing the
/// policy hides is left out; one it puts a warning before keeps the warning in ``Listing/warning``, for the screen to
/// show first; any other shows as it is, with no warning. Each decision reads the person's blocks as they are then, and
/// the deny list and labels as the closures give them, such as an `OperatorFeed`'s, whose labels are those of the
/// subjects the app follows.
///
/// It doesn't log: the service that filters with it logs how many listings it left out.
public struct ListingVisibility: Sendable {
    /// The listings shown of those given, in their order, each with the warning before it.
    private let decide: @Sendable ([Listing]) async -> [Listing]

    /// Creates the visibility of listings under `policy`.
    ///
    /// - Parameters:
    ///   - policy: What hides a listing and what puts a warning before it, and whose labels count.
    ///   - blocks: What the person blocks, such as their `BlockList`'s reader; nil, the default, for an app where
    ///     people block nothing.
    ///   - denyList: What the operator denies now, such as an `OperatorFeed`'s deny list; nothing by default.
    ///   - labels: The labels on a subject and on where it sits, such as an `OperatorFeed`'s; none by default.
    public init(
        policy: VisibilityPolicy,
        blocks: BlockList.Reader? = nil,
        denyList: @escaping @Sendable () async -> DenyList = { DenyList() },
        labels: @escaping @Sendable (ReportSubject) async -> [ContentLabel] = { _ in [] }
    ) {
        decide = { listings in
            guard !listings.isEmpty else { return [] }
            let blocked = blocks?.snapshot ?? BlockList.Snapshot(updatedDate: .distantPast)
            let denied = await denyList()
            var shown: [Listing] = []
            for var listing in listings {
                let subject = listing.reportSubject
                let labelled = await labels(subject)
                let text = listing.content.title + "\n" + listing.content.details
                switch policy.visibility(of: subject, text: text, labels: labelled, blocks: blocked, deny: denied) {
                case .show:
                    listing.warning = nil
                case .warn(let warning):
                    listing.warning = warning
                case .hide:
                    continue
                }
                shown.append(listing)
            }
            return shown
        }
    }

    /// The visibility the deprecated `hiding` closure gave: the listings it names are left out, and the rest show as
    /// they are.
    init(hiding: @escaping @Sendable (Listing) -> Bool) {
        decide = { listings in listings.filter { !hiding($0) } }
    }

    /// `listings` as the person may see them: in the same order, without those the policy hides, and with the warning
    /// before each one it warns about in ``Listing/warning``.
    public func visible(_ listings: [Listing]) async -> [Listing] {
        await decide(listings)
    }
}
