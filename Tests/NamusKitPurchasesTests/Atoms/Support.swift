import Foundation
import Synchronization
@testable import NamusKitPurchases

/// Records the events the `handle` closure was given, and can be told to fail.
final class EventRecorder: Sendable {
    struct Failure: Error {}

    private struct State {
        var events: [PurchaseEvent] = []
        var failing = false
        var failures = 0
    }

    private let state = Mutex(State())

    var events: [PurchaseEvent] { state.withLock { $0.events } }
    /// How many events it failed to handle.
    var failureCount: Int { state.withLock { $0.failures } }
    /// The purchases handled as bought, in order.
    var delivered: [Purchase] {
        events.compactMap { if case .purchased(let purchase) = $0 { purchase } else { nil } }
    }
    var deliveredIDs: [UInt64] { delivered.map(\.id) }
    /// The identifiers of the purchases handled as revoked, in order.
    var revokedIDs: [UInt64] {
        events.compactMap { if case .revoked(let purchase) = $0 { purchase.id } else { nil } }
    }

    func setFailing(_ failing: Bool) {
        state.withLock { $0.failing = failing }
    }

    var closure: @Sendable (PurchaseEvent) async throws -> Void {
        { event in
            try self.state.withLock { state in
                if state.failing {
                    state.failures += 1
                    throw Failure()
                }
                state.events.append(event)
            }
        }
    }
}

/// A gate a task waits at until the test opens it.
actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// How many tasks wait at the gate now.
    var waiterCount: Int { waiters.count }

    /// Waits until the gate is open.
    func pass() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// Opens the gate for every task waiting and every task that comes later.
    func open() {
        isOpen = true
        for waiter in waiters {
            waiter.resume()
        }
        waiters = []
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

    static let seasonPass = MarketplaceProduct(
        id: "season.pass",
        kind: .nonRenewingSubscription,
        displayName: "Season pass",
        displayPrice: "$4.99",
        price: 4.99,
        currencyCode: "USD"
    )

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

    static let all = [lifetime, coins, monthly, yearly, seasonPass]

    static func purchase(
        _ id: UInt64,
        of product: MarketplaceProduct = lifetime,
        purchasedAt purchaseDate: Date = start,
        signedAt signedDate: Date? = nil,
        expiresAt expirationDate: Date? = nil,
        revokedAt revocationDate: Date? = nil,
        isUpgraded: Bool = false,
        ownership: Purchase.Ownership = .purchased,
        offer: Purchase.Offer? = nil,
        signedRepresentation: String? = nil
    ) -> Purchase {
        Purchase(
            id: id,
            productID: product.id,
            productKind: product.kind,
            purchaseDate: purchaseDate,
            signedDate: signedDate,
            expirationDate: expirationDate,
            revocationDate: revocationDate,
            isUpgraded: isUpgraded,
            ownership: ownership,
            offer: offer,
            subscriptionGroupID: product.subscription?.groupID,
            signedRepresentation: signedRepresentation
        )
    }
}

/// A count that tasks can raise safely at once.
final class Counter: Sendable {
    private let count = Mutex(0)

    /// The count now.
    var value: Int { count.withLock { $0 } }

    /// Raises the count by one and returns the new count.
    @discardableResult
    func increment() -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }
}
