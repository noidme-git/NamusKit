import Foundation

/// What the person has access to right now: one verified purchase for each product they're entitled to.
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
/// A refunded or revoked purchase, a subscription replaced by an upgrade, an expired subscription and a consumable
/// never grant an entitlement.
public struct Entitlements: Sendable, Hashable {
    /// No entitlements: what a person who has bought nothing has.
    public static let empty = Entitlements(purchases: [])

    /// The purchase that grants each product, ordered by product identifier.
    public let purchases: [Purchase]

    /// The products the person is entitled to.
    public var productIDs: Set<String> { Set(purchases.map(\.productID)) }

    /// Whether there are none.
    public var isEmpty: Bool { purchases.isEmpty }

    /// Creates entitlements from purchases that grant access, keeping one purchase per product: the one that lasts
    /// longest, then the latest.
    ///
    /// The purchases are taken as they are: filter out those that no longer grant access before passing them in.
    ///
    /// - Parameter purchases: Purchases that grant access.
    public init(purchases: [Purchase]) {
        var best: [String: Purchase] = [:]
        for purchase in purchases {
            if let current = best[purchase.productID], !purchase.outlasts(current) { continue }
            best[purchase.productID] = purchase
        }
        self.purchases = best.values.sorted { $0.productID < $1.productID }
    }

    /// Whether the person is entitled to the product.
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

    /// These entitlements without the purchases that no longer grant access at `date`, such as subscriptions that
    /// have expired since they were read.
    func filtered(at date: Date) -> Entitlements {
        Entitlements(purchases: purchases.filter { $0.grantsAccess(at: date) })
    }
}

extension Purchase {
    /// Whether this purchase grants its product for longer than `other`: a purchase that never expires outlasts one
    /// that does, and between equal ends the later purchase wins.
    func outlasts(_ other: Purchase) -> Bool {
        switch (expirationDate, other.expirationDate) {
        case (nil, .some): return true
        case (.some, nil): return false
        case let (.some(mine), .some(theirs)) where mine != theirs: return mine > theirs
        default: return (purchaseDate, id) > (other.purchaseDate, other.id)
        }
    }
}
