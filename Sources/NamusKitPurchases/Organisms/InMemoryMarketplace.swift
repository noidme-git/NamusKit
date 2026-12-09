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
/// It behaves like the App Store where tests need it to. A completed purchase gets the next identifier, starting at
/// 1, and stays unfinished until finished; one of a product that lasts becomes the product's current entitlement,
/// beside any shared by family, and every purchase of a non-renewing subscription is one. A purchase fails with
/// ``PurchaseError/productUnavailable`` for a product it doesn't sell, with ``PurchaseError/paymentsNotAllowed``
/// while payments aren't allowed, and with ``PurchaseError/offerUnavailable`` for an offer the product it sells
/// doesn't list; one with an offer carries it. An auto-renewable subscription whose period has ended by its clock leaves the
/// current entitlements, unless ``setInGracePeriod(_:productID:)`` put it in a billing grace period.
///
/// To test what happens while a call is slow, ``hold(_:)`` the next call of a request and ``release(_:)`` it later.
public actor InMemoryMarketplace: Marketplace {
    /// What the marketplace does when asked for a purchase.
    public enum PurchaseBehavior: Sendable, Hashable {
        /// Charges and signs a purchase whose signature verifies.
        case complete
        /// Charges and signs a purchase whose signature doesn't verify, as a tampered one wouldn't.
        case completeUnverified
        /// Keeps the person's current subscription in the product's group and answers with its purchase, as the App
        /// Store does for a downgrade, which starts at the next renewal. Send the new subscription's purchase with
        /// ``send(_:)`` when it starts. Without a current subscription in the group, completes the purchase.
        case changeAtRenewal
        /// Waits for approval, such as Ask to Buy. Approve it later by sending the purchase with ``send(_:)``.
        case pending
        /// The person closes the payment sheet.
        case cancel
        /// Fails with the error.
        case fail(PurchaseError)
    }

    /// A request the marketplace can be told to fail or to hold.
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
        /// ``updates()``, which can be held but never fails.
        case updates
        /// ``currentEntitlements()``, which can be held but never fails.
        case entitlements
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
    /// How many sequences from ``updates()`` are open now: their readers haven't stopped or dropped them.
    public var listenerCount: Int { listeners.count }
    /// How many sequences from ``storefrontUpdates()`` are open now.
    public var storefrontListenerCount: Int { storefrontListeners.count }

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
    private var productsInGracePeriod: Set<String> = []
    private var heldRequests: Set<Request> = []
    private var waitingCalls: [Request: [CheckedContinuation<Void, Never>]] = [:]
    private var listeners: [Int: AsyncStream<Verification<Purchase>>.Continuation] = [:]
    private var storefront: MarketplaceStorefront?
    private var storefrontListeners: [Int: AsyncStream<MarketplaceStorefront>.Continuation] = [:]
    private var storefrontListenerID = 0
    private let now: @Sendable () -> Date

    /// Creates a marketplace.
    ///
    /// - Parameters:
    ///   - products: The products it sells.
    ///   - entitlements: The purchases the person already holds, reported as the current entitlements: the last one
    ///     for each product they bought, the last one for each product shared with them by family, and every one of
    ///     a non-renewing subscription.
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

    /// Makes a request fail with `error` from now on, or succeed again when `error` is nil. ``Request/updates`` and
    /// ``Request/entitlements`` never fail.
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

    /// Sets the person's storefront and reports it to every reader of ``storefrontUpdates()``, even when it's the one
    /// set before, as StoreKit may; none at first.
    public func setStorefront(_ storefront: MarketplaceStorefront) {
        self.storefront = storefront
        for listener in storefrontListeners.values {
            listener.yield(storefront)
        }
    }

    /// Sets whether an auto-renewable subscription is in a billing grace period, which keeps it among the current
    /// entitlements after its expiration date, as the App Store does while it retries the payment; false at first.
    ///
    /// - Parameters:
    ///   - isInGracePeriod: Whether the subscription is in a grace period.
    ///   - productID: The subscription's product identifier.
    public func setInGracePeriod(_ isInGracePeriod: Bool, productID: String) {
        if isInGracePeriod {
            productsInGracePeriod.insert(productID)
        } else {
            productsInGracePeriod.remove(productID)
        }
    }

    /// Makes the next call of `request` wait until ``release(_:)``. A held call works out its answer when it's made
    /// and returns it when released, as a slow marketplace would.
    ///
    /// - Parameter request: The request whose next call waits.
    public func hold(_ request: Request) {
        heldRequests.insert(request)
    }

    /// Lets the held calls of `request` return, and stops holding its next call if none came yet.
    ///
    /// - Parameter request: The request to let go.
    public func release(_ request: Request) {
        heldRequests.remove(request)
        for call in waitingCalls.removeValue(forKey: request) ?? [] {
            call.resume()
        }
    }

    /// How many calls of `request` are held now, waiting for ``release(_:)``.
    ///
    /// - Parameter request: The request.
    public func heldCallCount(of request: Request) -> Int {
        waitingCalls[request]?.count ?? 0
    }

    /// Sends a purchase that arrives outside a purchase request, such as a renewal, a refund or an approved Ask to
    /// Buy request, to every listener.
    ///
    /// The purchase is left unfinished. For a product that lasts, it becomes the product's current entitlement as
    /// the person owns it, bought or shared by family, or, when refunded, revoked or upgraded, ends that one. Send a
    /// purchase again without its revocation to reverse a refund.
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
        let answer = ids.compactMap { catalog[$0] }
        await waitIfHeld(.products)
        if let error = errors[.products] { throw error }
        return answer
    }

    /// Records the request, then does what ``setPurchaseBehavior(_:)`` set.
    public func purchase(
        _ productID: String,
        options: PurchaseOptions
    ) async throws(PurchaseError) -> PurchaseResponse {
        purchaseRequests.append(PurchaseRequest(productID: productID, options: options))
        guard let product = catalog[productID] else { throw .productUnavailable }
        guard paymentsAllowed else { throw .paymentsNotAllowed }
        if let offer = options.offer, !product.lists(offer) { throw .offerUnavailable }
        switch purchaseBehavior {
        case .complete:
            return .completed(complete(.verified(newPurchase(of: product, options: options))))
        case .completeUnverified:
            return .completed(complete(.unverified(newPurchase(of: product, options: options))))
        case .changeAtRenewal:
            if let groupID = product.subscription?.groupID,
               let current = held.entitlements.last(where: { $0.unsafeValue.subscriptionGroupID == groupID }) {
                return .completed(current)
            }
            return .completed(complete(.verified(newPurchase(of: product, options: options))))
        case .pending:
            return .pending
        case .cancel:
            return .cancelled
        case .fail(let error):
            throw error
        }
    }

    /// A new sequence of the purchases sent with ``send(_:)``.
    public func updates() async -> AsyncStream<Verification<Purchase>> {
        updatesCallCount += 1
        let id = updatesCallCount
        let (stream, continuation) = AsyncStream.makeStream(of: Verification<Purchase>.self)
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeListener(id) }
        }
        await waitIfHeld(.updates)
        return stream
    }

    /// A new sequence of the storefronts set with ``setStorefront(_:)``, starting with the one set last.
    public func storefrontUpdates() -> AsyncStream<MarketplaceStorefront> {
        storefrontListenerID += 1
        let id = storefrontListenerID
        let (stream, continuation) = AsyncStream.makeStream(of: MarketplaceStorefront.self)
        storefrontListeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeStorefrontListener(id) }
        }
        if let storefront {
            continuation.yield(storefront)
        }
        return stream
    }

    /// The current entitlements of each product, bought and shared by family, in the order they were first held,
    /// without auto-renewable subscriptions that have expired outside a grace period.
    public func currentEntitlements() async -> [Verification<Purchase>] {
        let date = now()
        let answer = held.entitlements.filter { entitlement in
            let purchase = entitlement.unsafeValue
            guard purchase.productKind == .autoRenewableSubscription,
                  let expirationDate = purchase.expirationDate,
                  expirationDate <= date else { return true }
            return productsInGracePeriod.contains(purchase.productID)
        }
        await waitIfHeld(.entitlements)
        return answer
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
        await waitIfHeld(.sync)
        if let error = errors[.sync] { throw error }
    }

    /// The subscriptions set for the group with ``setSubscriptions(_:inGroup:)``; none when none were.
    public func subscriptions(
        inGroup groupID: String
    ) async throws(PurchaseError) -> [Verification<GroupSubscription>] {
        await waitIfHeld(.subscriptions)
        if let error = errors[.subscriptions] { throw error }
        return subscriptionsByGroup[groupID] ?? []
    }

    /// Records the request and ends it as ``setRefundOutcome(_:)`` set.
    public func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome {
        refundRequestPurchaseIDs.append(purchase.id)
        await waitIfHeld(.refund)
        if let error = errors[.refund] { throw error }
        return refundOutcome
    }

    /// Counts the request. Send the redeemed purchase with ``send(_:)``.
    public func redeemOfferCode() async throws(PurchaseError) {
        offerCodeRequestCount += 1
        await waitIfHeld(.offerCode)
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
            offer: options.offer.map(Purchase.Offer.init),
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

    private func removeStorefrontListener(_ id: Int) {
        storefrontListeners[id] = nil
    }

    /// Waits for ``release(_:)`` when the call was held.
    private func waitIfHeld(_ request: Request) async {
        guard heldRequests.remove(request) != nil else { return }
        await withCheckedContinuation { (call: CheckedContinuation<Void, Never>) in
            waitingCalls[request, default: []].append(call)
        }
    }
}

/// The current entitlements, in the order they were first held: one for each product the person bought, one for each
/// product shared with them by family, and every purchase of a non-renewing subscription.
private struct HeldEntitlements {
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
