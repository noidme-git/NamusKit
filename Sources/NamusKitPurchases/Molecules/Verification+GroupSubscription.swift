// When a subscription the marketplace reports counts as verified: a rule over the kit's own values, so a marketplace
// adapter only maps its types into them.

extension Verification<GroupSubscription> {
    /// A subscription as the marketplace reports it, verified only when both its latest purchase and its renewal
    /// details verified: the marketplace signs each on its own, and either may have been changed.
    ///
    /// - Parameters:
    ///   - state: Where the subscription stands.
    ///   - latestPurchase: The subscription's latest purchase, and whether its signature verified.
    ///   - renewal: How it renews, and whether its signature verified.
    init(
        state: GroupSubscription.State,
        latestPurchase: Verification<Purchase>,
        renewal: Verification<GroupSubscription.Renewal>
    ) {
        let subscription = GroupSubscription(
            state: state,
            latestPurchase: latestPurchase.unsafeValue,
            renewal: renewal.unsafeValue
        )
        if case .verified = latestPurchase, case .verified = renewal {
            self = .verified(subscription)
        } else {
            self = .unverified(subscription)
        }
    }
}
