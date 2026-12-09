/// Something that happened to a verified purchase, which the app acts on before the purchase is finished.
///
/// ``PurchaseCenter`` sends each event to the app's `handle` closure. Give the person what a purchase bought on
/// ``purchased(_:)``, and take it back on ``revoked(_:)``:
///
/// ```swift
/// let purchaseCenter = PurchaseCenter(marketplace: AppStoreMarketplace(log: log), log: log) { event in
///     switch event {
///     case .purchased(let purchase) where purchase.productID == "com.example.coins.100":
///         try await wallet.addCoins(100 * purchase.quantity, forPurchase: purchase.id)
///     case .revoked(let purchase) where purchase.productID == "com.example.coins.100":
///         try await wallet.removeCoins(forPurchase: purchase.id)
///     default:
///         break
///     }
/// }
/// ```
///
/// Products that last, such as subscriptions and feature unlocks, need nothing here: they appear in and leave
/// ``Entitlements`` by themselves.
public enum PurchaseEvent: Sendable, Hashable {
    /// The person bought something, or a subscription renewed: give them what it bought.
    case purchased(Purchase)
    /// The marketplace refunded or revoked a purchase, as ``Purchase/revocationDate`` says: take back what it bought,
    /// if the app gave it. A revocation of a purchase the app never delivered can be ignored.
    case revoked(Purchase)

    /// The purchase the event is about.
    public var purchase: Purchase {
        switch self {
        case .purchased(let purchase), .revoked(let purchase): purchase
        }
    }

    /// The event a verified purchase brings, or nil for one that needs nothing from the app: a subscription
    /// replaced by an upgrade, which the higher subscription's own purchase follows.
    init?(_ purchase: Purchase) {
        if purchase.revocationDate != nil {
            self = .revoked(purchase)
        } else if purchase.isUpgraded {
            return nil
        } else {
            self = .purchased(purchase)
        }
    }
}

extension PurchaseEvent {
    /// The event's name, without its purchase, for logs.
    var logName: String {
        switch self {
        case .purchased: "purchased"
        case .revoked: "revoked"
        }
    }
}
