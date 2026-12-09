// What the in-memory marketplace reports as the current entitlements, kept as the App Store keeps them: a small
// composition of purchases, so it sits with the molecules.

/// The current entitlements, in the order they were first held: one for each product the person bought, one for each
/// product shared with them by family, and every purchase of a non-renewing subscription.
struct HeldEntitlements: Sendable {
    private var byKey: [Key: Verification<Purchase>] = [:]
    private var order: [Key] = []

    /// A product as the person owns it, bought or shared by family, or, for a non-renewing subscription, one purchase
    /// of it.
    private enum Key: Hashable {
        case product(String, Purchase.Ownership)
        case purchase(UInt64)

        init(_ purchase: Purchase) {
            self = purchase.productKind == .nonRenewingSubscription
                ? .purchase(purchase.id)
                : .product(purchase.productID, purchase.ownership)
        }
    }

    var entitlements: [Verification<Purchase>] { order.compactMap { byKey[$0] } }

    /// Makes a purchase of a product that lasts a current entitlement, replacing the earlier one the person owns the
    /// same way unless it's a non-renewing subscription, or ends that entitlement when the purchase was refunded,
    /// revoked or upgraded: a purchase no longer shared by family ends the shared one, and leaves the person's own.
    mutating func hold(_ entitlement: Verification<Purchase>) {
        let purchase = entitlement.unsafeValue
        guard purchase.productKind != .consumable else { return }
        let key = Key(purchase)
        if purchase.revocationDate != nil || purchase.isUpgraded {
            byKey[key] = nil
            order.removeAll { $0 == key }
        } else if byKey.updateValue(entitlement, forKey: key) == nil {
            order.append(key)
        }
    }
}
