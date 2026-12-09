// The App Store's current entitlements hold only the latest purchase of each non-renewing subscription, so a person
// who bought a pass again while an earlier one still ran would lose the time left on it. The marketplace reads the
// rest from the transaction history and merges them here.

extension Array where Element == Verification<Purchase> {
    /// These entitlements with their non-renewing subscriptions replaced by every one that stands, here or in
    /// `history`: once each, without those refunded or revoked, oldest first after the other entitlements, which keep
    /// their order.
    ///
    /// - Parameter history: Purchases of non-renewing subscriptions from the transaction history, verified or not.
    func mergingNonRenewingPurchases(from history: [Verification<Purchase>]) -> [Verification<Purchase>] {
        let isNonRenewing = { (entitlement: Verification<Purchase>) in
            entitlement.unsafeValue.productKind == .nonRenewingSubscription
        }
        var seen: Set<UInt64> = []
        let nonRenewing = (filter(isNonRenewing) + history.filter(isNonRenewing))
            .filter { $0.unsafeValue.revocationDate == nil && seen.insert($0.unsafeValue.id).inserted }
            .sorted { first, second in
                (first.unsafeValue.purchaseDate, first.unsafeValue.id)
                    < (second.unsafeValue.purchaseDate, second.unsafeValue.id)
            }
        return filter { !isNonRenewing($0) } + nonRenewing
    }
}
