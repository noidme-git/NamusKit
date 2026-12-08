import Foundation

/// A marketplace that lives in memory, for tests and previews: it sells the products it's given, takes purchases as
/// told, and records what it was asked.
///
/// ```swift
/// @Test func buyingProUnlocksIt() async {
///     let marketplace = InMemoryMarketplace(products: [pro])
///     let purchaseCenter = PurchaseCenter(marketplace: marketplace)
///     await purchaseCenter.start()
///
///     guard case .purchased = await purchaseCenter.purchase(pro) else { Issue.record("Not bought"); return }
///     #expect(await purchaseCenter.entitlements.contains(pro.id))
///     #expect(await marketplace.finishedPurchaseIDs.count == 1)
/// }
/// ```
///
/// It behaves like a marketplace where tests need it to. A completed purchase gets the next identifier, starting at
/// 1, and stays unfinished until finished; one of a product that lasts becomes the product's current entitlement.
/// A purchase fails with ``PurchaseError/productUnavailable`` for a product it doesn't sell, and with
/// ``PurchaseError/paymentsNotAllowed`` while payments aren't allowed. It reports what it holds as it is: it never
/// drops an expired subscription, so tests can see what the code using it does with one.
public actor InMemoryMarketplace: Marketplace {
    /// What the marketplace does when asked for a purchase.
    public enum PurchaseBehavior: Sendable, Hashable {
        /// Charges and signs a purchase whose signature verifies.
        case complete
        /// Charges and signs a purchase whose signature doesn't verify, as a tampered one wouldn't.
        case completeUnverified
        /// Waits for approval, such as Ask to Buy. Approve it later by sending the purchase with ``send(_:)``.
        case pending
        /// The person closes the payment sheet.
        case cancel
        /// Fails with the error.
        case fail(PurchaseError)
    }

    /// A request the marketplace can be told to fail.
    public enum Request: Sendable, Hashable, CaseIterable {
        /// ``products(for:)``.
        case products
        /// ``sync()``.
        case sync
        /// ``subscriptions(inGroup:)``.
        case subscriptions
        /// ``requestRefund(for:)``.
        case refund
        /// ``redeemOfferCode()``.
        case offerCode
    }

    /// A purchase the marketplace was asked for.
    public struct PurchaseRequest: Sendable, Hashable {
        /// The product asked for.
        public var productID: String
        /// The options it was asked with.
        public var options: PurchaseOptions

        /// A request, as a test expects it.
        ///
        /// - Parameters:
        ///   - productID: The product asked for.
        ///   - options: The options it was asked with.
        public init(productID: String, options: PurchaseOptions = PurchaseOptions()) {
            self.productID = productID
            self.options = options
        }
    }

    // MARK: What it was asked

    /// The purchases asked for, in order.
    public private(set) var purchaseRequests: [PurchaseRequest] = []
    /// The identifiers of the purchases finished, in order.
    public private(set) var finishedPurchaseIDs: [UInt64] = []
    /// How many times ``updates()`` was called: how many listeners were started.
    public private(set) var updatesCallCount = 0
    /// How many times ``sync()`` was called.
    public private(set) var syncCount = 0
    /// The identifiers of the purchases a refund was asked for, in order.
    public private(set) var refundRequestPurchaseIDs: [UInt64] = []
    /// How many times the offer code sheet was asked for.
    public private(set) var offerCodeRequestCount = 0

    // MARK: What it holds

    private var catalog: [String: MarketplaceProduct]
    private var held: HeldEntitlements
    private var unfinished: [Verification<Purchase>]
    private var subscriptionsByGroup: [String: [Verification<GroupSubscription>]] = [:]
    private var purchaseBehavior = PurchaseBehavior.complete
    private var errors: [Request: PurchaseError] = [:]
    private var refundOutcome = RefundRequestOutcome.submitted
    private var paymentsAllowed = true
    private var nextPurchaseID: UInt64 = 1
    private var listeners: [Int: AsyncStream<Verification<Purchase>>.Continuation] = [:]
    private let now: @Sendable () -> Date

    /// Creates a marketplace.
    ///
    /// - Parameters:
    ///   - products: The products it sells.
    ///   - entitlements: The purchases the person already holds, reported as the current entitlements; the last one
    ///     for each product counts.
    ///   - unfinished: Purchases left unfinished, as after a crash before they were delivered.
    ///   - now: The clock that dates new purchases and their subscription periods.
    public init(
        products: [MarketplaceProduct] = [],
        entitlements: [Verification<Purchase>] = [],
        unfinished: [Verification<Purchase>] = [],
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        catalog = Dictionary(products.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        self.unfinished = unfinished
        self.now = now
        var held = HeldEntitlements()
        for entitlement in entitlements {
            held.hold(entitlement)
        }
        self.held = held
        let highestID = (entitlements + unfinished).map(\.unsafeValue.id).max() ?? 0
        nextPurchaseID = highestID + 1
    }

    // MARK: Setting it up

    /// Sets what the marketplace does with the purchases asked for from now on; ``PurchaseBehavior/complete`` at
    /// first.
    public func setPurchaseBehavior(_ behavior: PurchaseBehavior) {
        purchaseBehavior = behavior
    }

    /// Makes a request fail with `error` from now on, or succeed again when `error` is nil.
    public func setError(_ error: PurchaseError?, for request: Request) {
        errors[request] = error
    }

    /// Sets whether the person can make payments; true at first.
    public func setCanMakePayments(_ canMakePayments: Bool) {
        paymentsAllowed = canMakePayments
    }

    /// Sets the subscriptions reported in a subscription group.
    public func setSubscriptions(_ subscriptions: [Verification<GroupSubscription>], inGroup groupID: String) {
        subscriptionsByGroup[groupID] = subscriptions
    }

    /// Sets how refund requests end; ``RefundRequestOutcome/submitted`` at first.
    public func setRefundOutcome(_ outcome: RefundRequestOutcome) {
        refundOutcome = outcome
    }

    /// Sends a purchase that arrives outside a purchase request, such as a renewal, a refund or an approved Ask to
    /// Buy request, to every listener.
    ///
    /// The purchase is left unfinished. For a product that lasts, it becomes the product's current entitlement, or,
    /// when refunded, revoked or upgraded, ends it.
    public func send(_ update: Verification<Purchase>) {
        unfinished.removeAll { $0.unsafeValue.id == update.unsafeValue.id }
        unfinished.append(update)
        held.hold(update)
        for listener in listeners.values {
            listener.yield(update)
        }
    }

    // MARK: Marketplace

    /// Whether payments are allowed, as ``setCanMakePayments(_:)`` set.
    public var canMakePayments: Bool { paymentsAllowed }

    /// The products it sells with the given identifiers, in the order asked for.
    public func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        if let error = errors[.products] { throw error }
        return ids.compactMap { catalog[$0] }
    }

    /// Records the request, then does what ``setPurchaseBehavior(_:)`` set.
    public func purchase(
        _ productID: String,
        options: PurchaseOptions
    ) async throws(PurchaseError) -> PurchaseResponse {
        purchaseRequests.append(PurchaseRequest(productID: productID, options: options))
        guard let product = catalog[productID] else { throw .productUnavailable }
        guard paymentsAllowed else { throw .paymentsNotAllowed }
        switch purchaseBehavior {
        case .complete:
            return .completed(complete(.verified(newPurchase(of: product, options: options))))
        case .completeUnverified:
            return .completed(complete(.unverified(newPurchase(of: product, options: options))))
        case .pending:
            return .pending
        case .cancel:
            return .cancelled
        case .fail(let error):
            throw error
        }
    }

    /// A new sequence of the purchases sent with ``send(_:)``.
    public func updates() -> AsyncStream<Verification<Purchase>> {
        updatesCallCount += 1
        let id = updatesCallCount
        let (stream, continuation) = AsyncStream.makeStream(of: Verification<Purchase>.self)
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeListener(id) }
        }
        return stream
    }

    /// The current entitlement of each product, in the order they were first held.
    public func currentEntitlements() -> [Verification<Purchase>] {
        held.entitlements
    }

    /// The purchases not yet finished, in the order they arrived.
    public func unfinishedPurchases() -> [Verification<Purchase>] {
        unfinished
    }

    /// Records the purchase as finished, and stops reporting it as unfinished.
    public func finish(_ purchase: Purchase) {
        unfinished.removeAll { $0.unsafeValue.id == purchase.id }
        finishedPurchaseIDs.append(purchase.id)
    }

    /// Counts the sync.
    public func sync() async throws(PurchaseError) {
        syncCount += 1
        if let error = errors[.sync] { throw error }
    }

    /// The subscriptions set for the group with ``setSubscriptions(_:inGroup:)``; none when none were.
    public func subscriptions(inGroup groupID: String) async throws(PurchaseError) -> [Verification<GroupSubscription>] {
        if let error = errors[.subscriptions] { throw error }
        return subscriptionsByGroup[groupID] ?? []
    }

    /// Records the request and ends it as ``setRefundOutcome(_:)`` set.
    public func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome {
        refundRequestPurchaseIDs.append(purchase.id)
        if let error = errors[.refund] { throw error }
        return refundOutcome
    }

    /// Counts the request. Send the redeemed purchase with ``send(_:)``.
    public func redeemOfferCode() async throws(PurchaseError) {
        offerCodeRequestCount += 1
        if let error = errors[.offerCode] { throw error }
    }

    // MARK: Helpers

    private func newPurchase(of product: MarketplaceProduct, options: PurchaseOptions) -> Purchase {
        let id = nextPurchaseID
        nextPurchaseID += 1
        let date = now()
        return Purchase(
            id: id,
            productID: product.id,
            productKind: product.kind,
            purchaseDate: date,
            expirationDate: product.subscription.map { $0.period.end(from: date) },
            quantity: options.quantity,
            appAccountToken: options.appAccountToken,
            subscriptionGroupID: product.subscription?.groupID
        )
    }

    private func complete(_ purchase: Verification<Purchase>) -> Verification<Purchase> {
        unfinished.append(purchase)
        held.hold(purchase)
        return purchase
    }

    private func removeListener(_ id: Int) {
        listeners[id] = nil
    }
}

/// The current entitlement of each product, in the order the products were first held.
private struct HeldEntitlements {
    private var byProduct: [String: Verification<Purchase>] = [:]
    private var order: [String] = []

    var entitlements: [Verification<Purchase>] { order.compactMap { byProduct[$0] } }

    /// Makes a purchase of a product that lasts its product's current entitlement, or ends the entitlement when the
    /// purchase was refunded, revoked or upgraded.
    mutating func hold(_ entitlement: Verification<Purchase>) {
        let purchase = entitlement.unsafeValue
        guard purchase.productKind != .consumable else { return }
        if purchase.revocationDate != nil || purchase.isUpgraded {
            byProduct[purchase.productID] = nil
            order.removeAll { $0 == purchase.productID }
        } else if byProduct.updateValue(entitlement, forKey: purchase.productID) == nil {
            order.append(purchase.productID)
        }
    }
}

extension BillingPeriod {
    /// When a period that starts at `date` ends, in the Gregorian calendar in UTC.
    func end(from date: Date) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? calendar.timeZone
        let component: Calendar.Component = switch unit {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
        return calendar.date(byAdding: component, value: value, to: date) ?? date
    }
}
