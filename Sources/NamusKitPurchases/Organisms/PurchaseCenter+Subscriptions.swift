import NamusKitCore

// Changes of a subscription's state that come without a purchase, such as a billing grace period ending: each reads
// the entitlements again, so readers hear of it while the app runs.
extension PurchaseCenter {
    // MARK: Subscription changes

    /// Takes a change of a subscription's state the marketplace reported, which came without a purchase, such as a
    /// grace period ending or billing retry starting, and reads the entitlements again. An unverified report changes
    /// nothing by itself: the read keeps only verified entitlements.
    func receive(_ subscription: Verification<GroupSubscription>) async {
        switch subscription {
        case .verified(let subscription):
            log.debug("""
                The subscription of purchase \(redacted: subscription.latestPurchase.id) is now \
                \(public: subscription.state.logName): reading the entitlements again
                """)
        case .unverified(let subscription):
            log.warning("""
                A change of the subscription of purchase \(redacted: subscription.latestPurchase.id) failed \
                verification: reading the entitlements anyway
                """)
        }
        await refreshEntitlements()
    }
}
