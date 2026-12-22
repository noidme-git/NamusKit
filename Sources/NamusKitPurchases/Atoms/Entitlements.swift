import Foundation

/// What the person has access to: one verified purchase for each product they're entitled to, and the
/// non-renewing subscriptions they bought, whose length the app decides.
///
/// Entitlements come from the device, never from a server: the marketplace signs each purchase, and the kit keeps
/// only those whose signature it verified. Gate features by product:
///
/// ```swift
/// if await purchaseCenter.entitlements.contains("com.example.pro.monthly") {
///     showProFeatures()
/// }
/// ```
///
/// A refunded or revoked purchase, a subscription replaced by an upgrade and a consumable never grant an
/// entitlement. An auto-renewable subscription counts while the marketplace reports it, which includes a billing
/// grace period after its period has ended.
///
/// A non-renewing subscription has no end the marketplace knows: the app sets how long each one lasts. So those
/// purchases are never in ``contains(_:)``; each one is in ``nonRenewingPurchases``, for the app to work out the
/// time bought:
///
/// ```swift
/// let passEnd = entitlements.nonRenewingPurchases
///     .filter { $0.productID == "com.example.season.pass" }
///     .reduce(Date.distantPast) { end, purchase in
///         Calendar.current.date(byAdding: .day, value: 90, to: max(end, purchase.purchaseDate)) ?? end
///     }
/// let hasPass = passEnd > .now
/// ```
public struct Entitlements: Sendable, Hashable {
    /// No entitlements: what a person who has bought nothing has.
    public static let empty = Entitlements(purchases: [])

    /// The purchase that grants each product, ordered by product identifier. Non-renewing subscriptions are in
    /// ``nonRenewingPurchases`` instead.
    public let purchases: [Purchase]

    /// Every standing purchase of a non-renewing subscription, oldest first, including those bought again while an
    /// earlier one still ran. The app decides how long each lasts.
    public let nonRenewingPurchases: [Purchase]

    /// The products the person is entitled to, without non-renewing subscriptions.
    public var productIDs: Set<String> { Set(purchases.map(\.productID)) }

    /// Whether there are none at all, non-renewing subscriptions included.
    public var isEmpty: Bool { purchases.isEmpty && nonRenewingPurchases.isEmpty }

    /// Creates entitlements from verified purchases.
    ///
    /// Purchases that never grant anything are left out: consumables, refunded or revoked purchases, and
    /// subscriptions replaced by an upgrade. Of the rest, a non-renewing subscription goes to
    /// ``nonRenewingPurchases``, and for every other product the one that lasts longest is kept, then the person's own
    /// over one shared by family, then the latest.
    /// Expiration dates are taken as they are: leave out what no longer grants access before passing it in.
    ///
    /// - Parameter purchases: Verified purchases.
    public init(purchases: [Purchase]) {
        var best: [String: Purchase] = [:]
        var nonRenewing: [Purchase] = []
        for purchase in purchases where purchase.isStanding {
            if purchase.productKind == .nonRenewingSubscription {
                nonRenewing.append(purchase)
                continue
            }
            if let current = best[purchase.productID], !purchase.outlasts(current) { continue }
            best[purchase.productID] = purchase
        }
        self.purchases = best.values.sorted { $0.productID < $1.productID }
        var seen: Set<UInt64> = []
        self.nonRenewingPurchases = nonRenewing
            .sorted { ($0.purchaseDate, $0.id) < ($1.purchaseDate, $1.id) }
            .filter { seen.insert($0.id).inserted }
    }

    /// Whether the person is entitled to the product. Always false for a non-renewing subscription, whose length
    /// the app decides from ``nonRenewingPurchases``.
    ///
    /// - Parameter productID: The product's identifier.
    public func contains(_ productID: String) -> Bool {
        purchases.contains { $0.productID == productID }
    }

    /// The purchase that grants the product, or nil when the person isn't entitled to it.
    ///
    /// - Parameter productID: The product's identifier.
    public func purchase(for productID: String) -> Purchase? {
        purchases.first { $0.productID == productID }
    }

    /// These entitlements without the subscriptions whose period was still running at `readDate`, when their read
    /// began, and has ended by `date`. A subscription whose period had already ended when it was read, as in a
    /// billing grace period, stays: the marketplace still reported it.
    func removingExpired(readAt readDate: Date, at date: Date) -> Entitlements {
        Entitlements(purchases: purchases.filter { purchase in
            guard let expirationDate = purchase.expirationDate else { return true }
            return expirationDate <= readDate || expirationDate > date
        } + nonRenewingPurchases)
    }

    /// The earliest end of a subscription period still running at `readDate`, when the read of these entitlements
    /// began: when they next change by themselves.
    func nextExpiration(after readDate: Date) -> Date? {
        purchases.compactMap(\.expirationDate).filter { $0 > readDate }.min()
    }
}

extension Purchase {
    /// Whether the purchase can grant anything: not a consumable, which the app delivers once instead, not refunded
    /// or revoked, and not replaced by an upgrade.
    var isStanding: Bool {
        productKind != .consumable && revocationDate == nil && !isUpgraded
    }

    /// Whether this purchase grants its product for longer than `other`: a purchase that never expires outlasts one
    /// that does. Between equal ends the person's own purchase wins over one shared by family, which they can't ask
    /// a refund for and which ends when the buyer stops sharing; then the later purchase wins.
    func outlasts(_ other: Purchase) -> Bool {
        switch (expirationDate, other.expirationDate) {
        case (nil, .some): return true
        case (.some, nil): return false
        case let (.some(mine), .some(theirs)) where mine != theirs: return mine > theirs
        default:
            if ownership != other.ownership { return ownership == .purchased }
            return (purchaseDate, id) > (other.purchaseDate, other.id)
        }
    }
}
