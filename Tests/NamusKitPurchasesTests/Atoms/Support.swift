import Foundation
import Synchronization
@testable import NamusKitPurchases

/// A clock the test moves by hand: it gives the date the kit reads, and the sleeps it waits on.
///
/// ``advance(by:)`` moves the date and ends every sleep whose deadline it passes. ``waitForSleepers(_:)`` tells a
/// test when the code under test has started waiting on the clock.
final class ManualClock: Clock {
    /// A moment on the clock: how far it is from the clock's start.
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        let id: Int
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct Watcher {
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var nextID = 0
        var sleepers: [Sleeper] = []
        var watchers: [Watcher] = []
    }

    private let start: Date
    private let state = Mutex(State())

    init(_ start: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.start = start
    }

    var now: Instant { state.withLock { $0.now } }

    var minimumResolution: Duration { .zero }

    /// The date now.
    var date: Date {
        let offset = now.offset.components
        return start.addingTimeInterval(TimeInterval(offset.seconds) + TimeInterval(offset.attoseconds) / 1e18)
    }

    /// The date as the closure the kit takes.
    var closure: @Sendable () -> Date { { self.date } }

    /// How many sleeps are waiting for the clock to move.
    var sleeperCount: Int { state.withLock { $0.sleepers.count } }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = state.withLock { state in
            defer { state.nextID += 1 }
            return state.nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let (outcome, ready) = state.withLock { state -> (Result<Void, any Error>?, [Watcher]) in
                    if Task.isCancelled {
                        return (.failure(CancellationError()), [])
                    }
                    if deadline <= state.now {
                        return (.success(()), [])
                    }
                    state.sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                    let waiting = state.sleepers.count
                    let ready = state.watchers.filter { $0.count <= waiting }
                    state.watchers.removeAll { $0.count <= waiting }
                    return (nil, ready)
                }
                for watcher in ready {
                    watcher.continuation.resume()
                }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            let sleeper = state.withLock { state in
                state.sleepers.firstIndex { $0.id == id }.map { state.sleepers.remove(at: $0) }
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    /// Moves the clock on by `seconds`, and ends every sleep whose deadline it passes.
    func advance(by seconds: TimeInterval) {
        let due = state.withLock { state in
            state.now = state.now.advanced(by: .seconds(seconds))
            let now = state.now
            let due = state.sleepers.filter { $0.deadline <= now }
            state.sleepers.removeAll { $0.deadline <= now }
            return due
        }
        for sleeper in due {
            sleeper.continuation.resume()
        }
    }

    /// Returns once at least `count` sleeps are waiting for the clock to move.
    func waitForSleepers(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isReady = state.withLock { state in
                guard state.sleepers.count < count else { return true }
                state.watchers.append(Watcher(count: count, continuation: continuation))
                return false
            }
            if isReady {
                continuation.resume()
            }
        }
    }
}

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

/// A marketplace that returns products in the reverse of the order asked for, as one that ignores the order might.
struct ReversingMarketplace: Marketplace {
    let base: InMemoryMarketplace

    init(_ base: InMemoryMarketplace) {
        self.base = base
    }

    var canMakePayments: Bool {
        get async { await base.canMakePayments }
    }

    func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        Array(try await base.products(for: ids).reversed())
    }

    func purchase(_ productID: String, options: PurchaseOptions) async throws(PurchaseError) -> PurchaseResponse {
        try await base.purchase(productID, options: options)
    }

    func updates() async -> AsyncStream<Verification<Purchase>> { await base.updates() }

    func currentEntitlements() async -> [Verification<Purchase>] { await base.currentEntitlements() }

    func unfinishedPurchases() async -> [Verification<Purchase>] { await base.unfinishedPurchases() }

    func finish(_ purchase: Purchase) async { await base.finish(purchase) }

    func sync() async throws(PurchaseError) { try await base.sync() }

    func subscriptions(inGroup groupID: String) async throws(PurchaseError) -> [Verification<GroupSubscription>] {
        try await base.subscriptions(inGroup: groupID)
    }

    func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome {
        try await base.requestRefund(for: purchase)
    }

    func redeemOfferCode() async throws(PurchaseError) { try await base.redeemOfferCode() }

    func storefrontUpdates() async -> AsyncStream<MarketplaceStorefront> { await base.storefrontUpdates() }
}

/// A marketplace that counts how often it was asked for the unfinished purchases, so a test knows when a restore
/// has moved on to handling them.
struct UnfinishedReadCountingMarketplace: Marketplace {
    let base: InMemoryMarketplace
    private let reads = Counter()

    init(_ base: InMemoryMarketplace) {
        self.base = base
    }

    /// How many times ``unfinishedPurchases()`` was called.
    var unfinishedReadCount: Int { reads.value }

    var canMakePayments: Bool {
        get async { await base.canMakePayments }
    }

    func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        try await base.products(for: ids)
    }

    func purchase(_ productID: String, options: PurchaseOptions) async throws(PurchaseError) -> PurchaseResponse {
        try await base.purchase(productID, options: options)
    }

    func updates() async -> AsyncStream<Verification<Purchase>> { await base.updates() }

    func currentEntitlements() async -> [Verification<Purchase>] { await base.currentEntitlements() }

    func unfinishedPurchases() async -> [Verification<Purchase>] {
        let unfinished = await base.unfinishedPurchases()
        reads.increment()
        return unfinished
    }

    func finish(_ purchase: Purchase) async { await base.finish(purchase) }

    func sync() async throws(PurchaseError) { try await base.sync() }

    func subscriptions(inGroup groupID: String) async throws(PurchaseError) -> [Verification<GroupSubscription>] {
        try await base.subscriptions(inGroup: groupID)
    }

    func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome {
        try await base.requestRefund(for: purchase)
    }

    func redeemOfferCode() async throws(PurchaseError) { try await base.redeemOfferCode() }

    func storefrontUpdates() async -> AsyncStream<MarketplaceStorefront> { await base.storefrontUpdates() }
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
