import Foundation
import NamusKitCore

/// Where an app's purchases are handled: it loads products, takes purchases, and keeps the person's entitlements
/// current.
///
/// Make one at launch, start it, and keep it for the app's life:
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
/// await purchaseCenter.start()
///
/// for await entitlements in await purchaseCenter.entitlementUpdates() {
///     isPro = entitlements.contains("com.example.pro.monthly")
/// }
/// ```
///
/// It holds to these rules, whichever ``Marketplace`` it's given:
///
/// - **Only verified purchases grant.** A purchase whose signature didn't verify is never handled, finished or
///   counted in ``entitlements``; it's logged and left for the marketplace to report again.
/// - **Handled, then finished.** Each verified purchase goes to the `handle` closure as a ``PurchaseEvent`` before
///   the marketplace is told it's finished: ``PurchaseEvent/purchased(_:)`` when bought or renewed, and
///   ``PurchaseEvent/revoked(_:)`` when refunded or revoked. When `handle` throws, the purchase stays unfinished and
///   is handled again at the next ``start()`` or ``restore()``. Each event goes to `handle` once while this object
///   lives, even when the marketplace reports the purchase twice at once; over the app's life it can go again, as
///   after a crash between handling and finishing it, so key what `handle` does by ``Purchase/id``.
/// - **Listening starts once.** ``start()`` listens for purchases that arrive outside a call to
///   ``purchase(_:options:)``, such as renewals, refunds and purchases made on another device; calling it again does
///   nothing until ``stop()``.
/// - **Entitlements come from the device.** No server is asked: ``entitlements`` are what the marketplace reported
///   on this device at the last read, which includes a subscription in a billing grace period, without the
///   subscriptions whose period has ended since. While started, a subscription's end is watched, so
///   ``entitlementUpdates()`` hears of it when it comes.
public actor PurchaseCenter {
    private let marketplace: any Marketplace
    private let log: Log
    private let now: @Sendable () -> Date
    private let sleep: @Sendable (Duration) async throws -> Void
    private let handle: @Sendable (PurchaseEvent) async throws -> Void

    /// Each start's number, so a start that a stop overtook while it waited doesn't start listening.
    private var startCount = 0
    private var isStarted = false
    private var listener: Task<Void, Never>?
    /// Waits for the next subscription period to end, then reads the entitlements again.
    private var expiryWatch: Task<Void, Never>?

    /// What the marketplace reported at the last read, and when that read was.
    private var reported = Entitlements.empty
    private var readDate = Date.distantPast
    /// The entitlements last sent to subscribers, so they hear only of changes.
    private var published = Entitlements.empty
    /// Each refresh's number, and the number of the latest refresh applied, so a slow read never overwrites a newer
    /// one.
    private var refreshCount = 0
    private var appliedRefresh = 0
    private var subscribers: [Int: AsyncStream<Entitlements>.Continuation] = [:]
    private var subscriberCount = 0

    /// Events being handled now, which a second report of the same purchase waits for, and those handled and
    /// finished since this object was made, which are skipped.
    private var handling: [EventKey: Task<Void, Never>] = [:]
    private var handled: Set<EventKey> = []

    /// Creates a purchase center. Nothing happens until ``start()``.
    ///
    /// - Parameters:
    ///   - marketplace: Where products are sold: ``AppStoreMarketplace`` in the app, ``InMemoryMarketplace`` in tests.
    ///   - log: Where to write what happens, under the "purchases" category. Purchase identifiers are redacted.
    ///   - clock: The clock that waits for a subscription period to end.
    ///   - now: The date now, which decides whether a subscription period has ended.
    ///   - handle: Gives the person what a verified purchase bought, such as credits for a consumable, and takes it
    ///     back when the purchase is refunded or revoked. Called before the purchase is finished; throw to leave it
    ///     unfinished and have it handled again later. Products that last need nothing here: they appear in
    ///     ``entitlements``.
    public init(
        marketplace: any Marketplace,
        log: Log = .disabled,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        handle: @escaping @Sendable (PurchaseEvent) async throws -> Void = { _ in }
    ) {
        var log = log
        log.category = "purchases"
        self.marketplace = marketplace
        self.log = log
        self.now = now
        self.sleep = { try await clock.sleep(for: $0) }
        self.handle = handle
    }

    deinit {
        listener?.cancel()
        expiryWatch?.cancel()
        for subscriber in subscribers.values {
            subscriber.finish()
        }
    }

    // MARK: Starting

    /// Starts listening for purchases that arrive outside a call to ``purchase(_:options:)``, handles and finishes
    /// those left unfinished, reads the entitlements, and watches for subscription periods to end.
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
                await self?.receive(update)
            }
        }
        log.info("Started listening for purchases")
        await handleUnfinished()
        await refreshEntitlements()
    }

    /// Stops listening for purchases and watching for subscription periods to end. The entitlements stay as they
    /// were last read, without subscriptions whose period ends meanwhile.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        listener?.cancel()
        listener = nil
        expiryWatch?.cancel()
        expiryWatch = nil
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
        let found = try await marketplace.products(for: unique)
        let byID = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let products = unique.compactMap { byID[$0] }
        if products.count < unique.count {
            log.notice("Found \(products.count) of \(unique.count) products")
        }
        return products
    }

    /// Asks the person to buy a product, showing the marketplace's payment sheet.
    ///
    /// A verified purchase goes to `handle` and is finished before this returns, and a product that lasts is already
    /// in ``entitlements``. When `handle` throws, the purchase is still ``PurchaseOutcome/purchased(_:)``, since the
    /// person paid: it stays unfinished and goes to `handle` again at the next ``start()`` or ``restore()``.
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
            await handleAndFinish(purchase)
            await refreshEntitlements()
            return .purchased(purchase)
        }
    }

    // MARK: Entitlements

    /// What the person has access to now: the entitlements last read from the marketplace, without the
    /// subscriptions whose period has ended since.
    public var entitlements: Entitlements {
        reported.removingExpired(readAt: readDate, at: now())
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
    /// They're read at ``start()``, after each purchase and restore, whenever a purchase arrives, and, while
    /// started, when a subscription period ends. The marketplace alone knows when a billing grace period ends, so
    /// read them again when the app returns to the foreground.
    public func refreshEntitlements() async {
        refreshCount += 1
        let refresh = refreshCount
        // Read in a task of its own, so a caller's cancellation can't cut the read short and drop entitlements.
        let current = await Task { [marketplace] in await marketplace.currentEntitlements() }.value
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
        reported = Entitlements(purchases: verified)
        readDate = now()
        publish()
        watchForExpiry()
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

    /// Brings the person's purchases up to date with the marketplace, handles any left unfinished, and reads the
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
        await handleUnfinished()
        await refreshEntitlements()
    }

    /// Shows the marketplace's sheet for asking for a refund of a purchase.
    ///
    /// The marketplace decides later. A refund arrives as a ``PurchaseEvent/revoked(_:)`` event, and the purchase
    /// leaves ``entitlements``.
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
    /// A redeemed code arrives as a purchase, handled and added to the entitlements once ``start()`` has been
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

    private func receive(_ update: Verification<Purchase>) async {
        switch update {
        case .verified(let purchase):
            log.info("Purchase \(redacted: purchase.id) of \(public: purchase.productID) arrived")
            await handleAndFinish(purchase)
        case .unverified(let purchase):
            log.warning("Ignored purchase \(redacted: purchase.id) of \(public: purchase.productID): unverified")
        }
        await refreshEntitlements()
    }

    private func handleUnfinished() async {
        for unfinished in await marketplace.unfinishedPurchases() {
            switch unfinished {
            case .verified(let purchase):
                await handleAndFinish(purchase)
            case .unverified(let purchase):
                log.warning("Left purchase \(redacted: purchase.id) unfinished: failed verification")
            }
        }
    }

    /// Sends a verified purchase's event to `handle`, then finishes it. A purchase whose event is being handled now
    /// waits for that to end; one whose event was already handled is skipped.
    private func handleAndFinish(_ purchase: Purchase) async {
        let key = EventKey(purchase)
        if let running = handling[key] {
            await running.value
            return
        }
        guard !handled.contains(key) else { return }
        // A task of its own, so a second report of the purchase can wait for it, and a caller's cancellation can't
        // stop it between handling and finishing.
        let running = Task { await self.runHandling(purchase, key: key) }
        handling[key] = running
        await running.value
        handling[key] = nil
    }

    private func runHandling(_ purchase: Purchase, key: EventKey) async {
        if let event = PurchaseEvent(purchase) {
            do {
                try await handle(event)
            } catch {
                log.error("Couldn't handle purchase \(redacted: purchase.id), left unfinished: \(error)")
                return
            }
        }
        await marketplace.finish(purchase)
        handled.insert(key)
    }

    // MARK: Entitlements over time

    private func publish() {
        let current = entitlements
        guard current != published else { return }
        published = current
        log.info("Entitled to \(current.purchases.count) products")
        for subscriber in subscribers.values {
            subscriber.yield(current)
        }
    }

    /// While started, waits until the next subscription period that was running at the last read ends, then reads
    /// the entitlements again: the marketplace says whether the subscription renewed, entered a grace period or
    /// ended. Replaces the wait set by the read before.
    private func watchForExpiry() {
        expiryWatch?.cancel()
        expiryWatch = nil
        guard isStarted, let expiration = reported.nextExpiration(after: readDate) else { return }
        let delay = Duration.seconds(max(0, expiration.timeIntervalSince(now())))
        expiryWatch = Task { [weak self, sleep] in
            do {
                try await sleep(delay)
            } catch {
                return
            }
            await self?.refreshEntitlements()
        }
    }

    private func removeSubscriber(_ id: Int) {
        subscribers[id] = nil
    }
}

/// Which event of which purchase: a purchase's grant and its later revocation are handled once each.
private struct EventKey: Hashable {
    let purchaseID: UInt64
    let isRevocation: Bool

    init(_ purchase: Purchase) {
        purchaseID = purchase.id
        isRevocation = purchase.revocationDate != nil
    }
}
