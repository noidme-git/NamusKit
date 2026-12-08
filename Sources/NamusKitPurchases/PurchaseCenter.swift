import Foundation
import NamusKitCore

/// An app's purchases: it loads products, takes purchases, and keeps the person's entitlements current.
///
/// Make one at launch, start it, and keep it for the app's life:
///
/// ```swift
/// let purchaseCenter = PurchaseCenter(marketplace: AppStoreMarketplace(log: log), log: log) { purchase in
///     if purchase.productID == "com.example.coins.100" {
///         try await wallet.addCoins(100 * purchase.quantity, forPurchase: purchase.id)
///     }
/// }
/// await purchaseCenter.start()
///
/// for await entitlements in await purchaseCenter.entitlementUpdates() {
///     isPro = entitlements.contains("com.example.pro.monthly")
/// }
/// ```
///
/// It holds to these rules, whichever ``Marketplace`` it's given:
///
/// - **Only verified purchases grant.** A purchase whose signature didn't verify is never delivered, finished or
///   counted in ``entitlements``; it's logged and left for the marketplace to report again.
/// - **Delivered, then finished.** Each verified purchase goes to the `deliver` closure before the marketplace is
///   told it's finished. When `deliver` throws, the purchase stays unfinished and is delivered again at the next
///   ``start()`` or ``restore()``. A purchase can be delivered more than once over the app's life, as after a crash
///   between delivering and finishing it, so key what `deliver` does by ``Purchase/id``.
/// - **Listening starts once.** ``start()`` listens for purchases that arrive outside a call to
///   ``purchase(_:options:)``, such as renewals, refunds and purchases made on another device; calling it again does
///   nothing until ``stop()``.
/// - **Entitlements come from the device.** No server is asked: ``entitlements`` are the marketplace's signed record
///   on this device, without refunded, upgraded, expired and consumable purchases.
public actor PurchaseCenter {
    private let marketplace: any Marketplace
    private let log: Log
    private let now: @Sendable () -> Date
    private let deliver: @Sendable (Purchase) async throws -> Void

    /// Each start's number, so a start that a stop overtook while it waited doesn't start listening.
    private var startCount = 0
    private var isStarted = false
    private var listener: Task<Void, Never>?

    /// The purchases that granted access when the entitlements were last read from the marketplace.
    private var grants = Entitlements.empty
    /// The entitlements last sent to subscribers, so they hear only of changes.
    private var published = Entitlements.empty
    /// Each refresh's number, and the number of the latest refresh applied, so a slow read never overwrites a newer
    /// one.
    private var refreshCount = 0
    private var appliedRefresh = 0
    private var subscribers: [Int: AsyncStream<Entitlements>.Continuation] = [:]
    private var subscriberCount = 0

    /// Purchases being delivered now, and those finished since this object was made: the marketplace can report one
    /// purchase both as unfinished and as an update, and it's delivered once.
    private var delivering: Set<UInt64> = []
    private var finished: Set<UInt64> = []

    /// Creates an app's purchases. Nothing happens until ``start()``.
    ///
    /// - Parameters:
    ///   - marketplace: Where products are sold: ``AppStoreMarketplace`` in the app, ``InMemoryMarketplace`` in tests.
    ///   - log: Where to write what happens, under the "purchases" category. Purchase identifiers are redacted.
    ///   - now: The clock that decides whether a subscription has expired.
    ///   - deliver: Gives the person what a verified purchase bought, such as credits for a consumable. Called before
    ///     the purchase is finished, at least once for each purchase; throw to leave it unfinished and have it
    ///     delivered again later. Products that last need nothing here: they appear in ``entitlements``.
    public init(
        marketplace: any Marketplace,
        log: Log = .disabled,
        now: @escaping @Sendable () -> Date = { Date() },
        deliver: @escaping @Sendable (Purchase) async throws -> Void = { _ in }
    ) {
        var log = log
        log.category = "purchases"
        self.marketplace = marketplace
        self.log = log
        self.now = now
        self.deliver = deliver
    }

    deinit {
        listener?.cancel()
        for subscriber in subscribers.values {
            subscriber.finish()
        }
    }

    // MARK: Starting

    /// Starts listening for purchases that arrive outside a call to ``purchase(_:options:)``, delivers and finishes
    /// those left unfinished, and reads the entitlements.
    ///
    /// Call it as early as possible at launch, so no purchase waits. Calling it again while started does nothing.
    public func start() async {
        guard !isStarted else { return }
        isStarted = true
        startCount += 1
        let start = startCount
        let updates = await marketplace.updates()
        guard isStarted, start == startCount else { return }
        listener = Task { [weak self] in
            for await update in updates {
                await self?.handle(update)
            }
        }
        log.info("Started listening for purchases")
        await deliverUnfinished()
        await refreshEntitlements()
    }

    /// Stops listening for purchases. The entitlements stay as they were last read.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        listener?.cancel()
        listener = nil
        log.info("Stopped listening for purchases")
    }

    // MARK: Products and purchasing

    /// Whether the person can make payments on this device. When they can't, such as under Screen Time, hide or
    /// disable the buy buttons instead of letting a purchase fail.
    public var canMakePayments: Bool {
        get async { await marketplace.canMakePayments }
    }

    /// The products with the given identifiers, in the order asked for, once each, leaving out those not sold in the
    /// person's storefront.
    ///
    /// - Parameter ids: The products' identifiers.
    /// - Returns: The products found, with names and prices for the person's storefront.
    public func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        var seen: Set<String> = []
        let unique = ids.filter { seen.insert($0).inserted }
        guard !unique.isEmpty else { return [] }
        let products = try await marketplace.products(for: unique)
        if products.count < unique.count {
            log.notice("Found \(products.count) of \(unique.count) products")
        }
        return products
    }

    /// Asks the person to buy a product, showing the marketplace's payment sheet.
    ///
    /// A verified purchase is delivered and finished before this returns, and a product that lasts is already in
    /// ``entitlements``.
    ///
    /// - Parameters:
    ///   - product: The product, as ``products(for:)`` returned it.
    ///   - options: How many to buy, and the app's account identifier to tie the purchase to.
    /// - Returns: How the purchase ended.
    public func purchase(
        _ product: MarketplaceProduct,
        options: PurchaseOptions = PurchaseOptions()
    ) async -> PurchaseOutcome {
        guard options.quantity >= 1 else { return .failed(.invalidQuantity) }
        let response: PurchaseResponse
        do {
            response = try await marketplace.purchase(product.id, options: options)
        } catch .cancelled {
            return .cancelled
        } catch {
            log.error("Couldn't buy \(public: product.id): \(error)")
            return .failed(error)
        }
        switch response {
        case .pending:
            log.info("Purchase of \(public: product.id) is waiting for approval")
            return .pending
        case .cancelled:
            return .cancelled
        case .completed(.unverified(let purchase)):
            log.error("Purchase \(redacted: purchase.id) of \(public: product.id) failed verification")
            return .failed(.verificationFailed)
        case .completed(.verified(let purchase)):
            log.info("Bought \(public: product.id) as purchase \(redacted: purchase.id)")
            await deliverAndFinish(purchase)
            await refreshEntitlements()
            return .purchased(purchase)
        }
    }

    // MARK: Entitlements

    /// What the person has access to now: the entitlements last read from the marketplace, without subscriptions
    /// that have expired since.
    public var entitlements: Entitlements {
        grants.filtered(at: now())
    }

    /// The entitlements now, then again each time they change, for as long as the caller reads them.
    ///
    /// Each call returns a new sequence. A reader that falls behind gets the newest entitlements, skipping those in
    /// between.
    public func entitlementUpdates() -> AsyncStream<Entitlements> {
        let (stream, continuation) = AsyncStream.makeStream(of: Entitlements.self, bufferingPolicy: .bufferingNewest(1))
        subscriberCount += 1
        let id = subscriberCount
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        continuation.yield(entitlements)
        return stream
    }

    /// Reads the entitlements from the marketplace again.
    ///
    /// They're read at ``start()``, after each purchase and restore, and whenever a purchase arrives. A subscription
    /// that runs out arrives as nothing at all, so read them again when the app returns to the foreground.
    public func refreshEntitlements() async {
        refreshCount += 1
        let refresh = refreshCount
        let current = await marketplace.currentEntitlements()
        guard refresh > appliedRefresh else { return }
        appliedRefresh = refresh
        var verified: [Purchase] = []
        for entitlement in current {
            switch entitlement {
            case .verified(let purchase):
                verified.append(purchase)
            case .unverified(let purchase):
                log.warning("Left out purchase \(redacted: purchase.id) of \(public: purchase.productID): unverified")
            }
        }
        let date = now()
        grants = Entitlements(purchases: verified.filter { $0.grantsAccess(at: date) })
        publish()
    }

    /// The person's subscription in a subscription group, or nil when they've never had one there.
    ///
    /// When the person has more than one in the group, such as their own and one shared by family, it's the one
    /// with the most access, then the one whose period ends last. Subscriptions whose signatures don't verify are
    /// left out.
    ///
    /// - Parameter groupID: The subscription group's identifier.
    /// - Returns: The subscription, with its state and renewal details.
    public func subscription(inGroup groupID: String) async throws(PurchaseError) -> GroupSubscription? {
        let subscriptions = try await marketplace.subscriptions(inGroup: groupID)
        var best: GroupSubscription?
        for subscription in subscriptions {
            guard case .verified(let subscription) = subscription else {
                log.warning("Left out a subscription in \(public: groupID): failed verification")
                continue
            }
            if best.map({ subscription.ranksAbove($0) }) ?? true {
                best = subscription
            }
        }
        return best
    }

    // MARK: Restoring, refunds and offer codes

    /// Brings the person's purchases up to date with the marketplace, delivers any left unfinished, and reads the
    /// entitlements again.
    ///
    /// Purchases normally stay current without it. Offer it as a Restore Purchases button, and call it only when the
    /// person taps it: the marketplace may ask them to sign in.
    ///
    /// - Throws: ``PurchaseError/cancelled`` when the person closes the sign-in sheet, or why the marketplace couldn't
    ///   be brought up to date.
    public func restore() async throws(PurchaseError) {
        do {
            try await marketplace.sync()
        } catch {
            log.warning("Couldn't restore purchases: \(error)")
            throw error
        }
        log.info("Restored purchases")
        await deliverUnfinished()
        await refreshEntitlements()
    }

    /// Shows the marketplace's sheet for asking for a refund of a purchase.
    ///
    /// The marketplace decides later. A refund arrives as a revoked purchase, which leaves ``entitlements``.
    ///
    /// - Parameter purchase: The purchase to refund, such as one from ``entitlements``.
    /// - Returns: Whether the person sent the request.
    public func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome {
        do {
            let outcome = try await marketplace.requestRefund(for: purchase)
            log.info("Refund request for purchase \(redacted: purchase.id) sent: \(outcome == .submitted)")
            return outcome
        } catch {
            log.warning("Couldn't request a refund for purchase \(redacted: purchase.id): \(error)")
            throw error
        }
    }

    /// Shows the marketplace's sheet for redeeming an offer code.
    ///
    /// A redeemed code arrives as a purchase, delivered and added to the entitlements once ``start()`` has been
    /// called.
    public func redeemOfferCode() async throws(PurchaseError) {
        do {
            try await marketplace.redeemOfferCode()
        } catch {
            log.warning("Couldn't show the offer code sheet: \(error)")
            throw error
        }
    }

    // MARK: Handling purchases

    private func handle(_ update: Verification<Purchase>) async {
        switch update {
        case .verified(let purchase):
            log.info("Purchase \(redacted: purchase.id) of \(public: purchase.productID) arrived")
            await deliverAndFinish(purchase)
        case .unverified(let purchase):
            log.warning("Ignored purchase \(redacted: purchase.id) of \(public: purchase.productID): unverified")
        }
        await refreshEntitlements()
    }

    private func deliverUnfinished() async {
        for unfinished in await marketplace.unfinishedPurchases() {
            switch unfinished {
            case .verified(let purchase):
                await deliverAndFinish(purchase)
            case .unverified(let purchase):
                log.warning("Left purchase \(redacted: purchase.id) unfinished: failed verification")
            }
        }
    }

    /// Delivers a verified purchase, unless it was refunded, revoked or replaced by an upgrade, then finishes it. A
    /// purchase already being delivered, or already finished, is skipped.
    private func deliverAndFinish(_ purchase: Purchase) async {
        guard !finished.contains(purchase.id), delivering.insert(purchase.id).inserted else { return }
        defer { delivering.remove(purchase.id) }
        if purchase.revocationDate == nil, !purchase.isUpgraded {
            do {
                try await deliver(purchase)
            } catch {
                log.error("Couldn't deliver purchase \(redacted: purchase.id), left unfinished: \(error)")
                return
            }
        }
        await marketplace.finish(purchase)
        finished.insert(purchase.id)
    }

    private func publish() {
        let current = entitlements
        guard current != published else { return }
        published = current
        log.info("Entitled to \(current.purchases.count) products")
        for subscriber in subscribers.values {
            subscriber.yield(current)
        }
    }

    private func removeSubscriber(_ id: Int) {
        subscribers[id] = nil
    }
}
