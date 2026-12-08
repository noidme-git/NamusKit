import Foundation
import Synchronization
@testable import NamusKitPurchases

/// A clock the test moves by hand.
final class ManualClock: Sendable {
    private let current: Mutex<Date>

    init(_ date: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        current = Mutex(date)
    }

    var now: Date { current.withLock { $0 } }

    func advance(by interval: TimeInterval) {
        current.withLock { $0 += interval }
    }

    /// The clock as the closure the kit takes.
    var closure: @Sendable () -> Date { { self.now } }
}

/// Records what the `deliver` closure was given, and can be told to fail.
final class DeliveryRecorder: Sendable {
    struct Failure: Error {}

    private let state = Mutex<(delivered: [Purchase], failing: Bool)>(([], false))

    var delivered: [Purchase] { state.withLock { $0.delivered } }
    var deliveredIDs: [UInt64] { delivered.map(\.id) }

    func setFailing(_ failing: Bool) {
        state.withLock { $0.failing = failing }
    }

    var closure: @Sendable (Purchase) async throws -> Void {
        { purchase in
            try self.state.withLock { state in
                if state.failing { throw Failure() }
                state.delivered.append(purchase)
            }
        }
    }
}

/// Waits, without sleeping, until `condition` holds: it lets other tasks run between checks, up to a bound.
func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0..<10_000 {
        if await condition() { return true }
        await Task.yield()
    }
    return await condition()
}

enum Sample {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    static let lifetime = MarketplaceProduct(
        id: "lifetime",
        kind: .nonConsumable,
        displayName: "Lifetime",
        displayPrice: "$9.99",
        price: 9.99,
        currencyCode: "USD"
    )

    static let coins = MarketplaceProduct(
        id: "coins",
        kind: .consumable,
        displayName: "100 coins",
        displayPrice: "$0.99",
        price: 0.99,
        currencyCode: "USD"
    )

    static let monthly = MarketplaceProduct(
        id: "pro.monthly",
        kind: .autoRenewableSubscription,
        displayName: "Pro monthly",
        displayPrice: "$2.99",
        price: 2.99,
        currencyCode: "USD",
        subscription: SubscriptionTerms(groupID: "pro", period: BillingPeriod(1, .month))
    )

    static let yearly = MarketplaceProduct(
        id: "pro.yearly",
        kind: .autoRenewableSubscription,
        displayName: "Pro yearly",
        displayPrice: "$29.99",
        price: 29.99,
        currencyCode: "USD",
        subscription: SubscriptionTerms(groupID: "pro", period: BillingPeriod(1, .year))
    )

    static let all = [lifetime, coins, monthly, yearly]

    static func purchase(
        _ id: UInt64,
        of product: MarketplaceProduct = lifetime,
        purchasedAt purchaseDate: Date = start,
        expiresAt expirationDate: Date? = nil,
        revokedAt revocationDate: Date? = nil,
        isUpgraded: Bool = false,
        ownership: Purchase.Ownership = .purchased,
        offer: Purchase.Offer? = nil
    ) -> Purchase {
        Purchase(
            id: id,
            productID: product.id,
            productKind: product.kind,
            purchaseDate: purchaseDate,
            expirationDate: expirationDate,
            revocationDate: revocationDate,
            isUpgraded: isUpgraded,
            ownership: ownership,
            offer: offer,
            subscriptionGroupID: product.subscription?.groupID
        )
    }
}
