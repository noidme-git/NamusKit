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
///         try await wallet.removeCoins(forPurchase: purchase.id, percentage: purchase.revocationPercentage ?? 100)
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
///   the marketplace is told it's finished: ``PurchaseEvent/purchased(_:)`` when bought or renewed, or when the
///   marketplace reverses a refund, and ``PurchaseEvent/revoked(_:)`` when refunded or revoked. When `handle` throws,
///   the purchase stays unfinished and is handled again at the next ``start()`` or ``restore()``, or when the
///   marketplace reports it again, even if that comes while the failing attempt is still running. The reports of one
///   purchase are handled one at a time. Once `handle` succeeds, the same state of a purchase isn't sent again while
///   this object lives, even when the marketplace reports it twice at once, and a report signed before one already
///   handled is skipped, as ``Purchase/signedDate`` says; over the app's life an event can go again, as after a
///   crash between handling and finishing it, so key what `handle` does by ``Purchase/id``.
/// - **Listening starts once.** ``start()`` listens for purchases that arrive outside a call to
///   ``purchase(_:options:)``, such as renewals, refunds and purchases made on another device, for changes of a
///   subscription's state, and for changes of the person's storefront; calling it again does nothing until
///   ``stop()``.
/// - **Entitlements come from the device.** No server is asked: ``entitlements`` are what the marketplace reported
///   on this device at the last read, which includes a subscription in a billing grace period, without the
///   subscriptions whose period has ended since. While started, a subscription's end is watched, and a change of its
///   state the marketplace reports, such as a grace period ending, reads them again, so ``entitlementUpdates()``
///   hears of either when it comes. The marketplace counts a purchase whether or not it's finished, so they're read
///   before purchases are handled, at ``start()``, at ``restore()`` and as each purchase arrives, while `handle` runs
///   for another: they never wait for `handle`. Only ``purchase(_:options:)`` returns after both.
public actor PurchaseCenter {
    let marketplace: any Marketplace
    let log: Log
    private let now: @Sendable () -> Date
    private let stopwatch: Stopwatch
    /// The app's closure, which `PurchaseCenter+Handling.swift` hands each verified purchase's event.
    let handle: @Sendable (PurchaseEvent) async throws -> Void

    /// Each start's number, so a start that a stop overtook while it waited doesn't start listening.
    private var startCount = 0
    private var isStarted = false
    /// The tasks that read the marketplace's purchases, subscription changes and storefronts while started, and the
    /// one that hands the purchases that arrive to `handle` in turn.
    private var listeners: [Task<Void, Never>] = []
    /// Waits for the next subscription period to end, then reads the entitlements again.
    private var expiryWatch: Task<Void, Never>?

    /// What the marketplace reported at the last read, and when that read began.
    private var reported = Entitlements.empty
    private var readDate = Date.distantPast
    /// The entitlements last sent to readers, so they hear only of changes.
    private var published = Entitlements.empty
    /// Each refresh's number, and the number of the latest refresh applied, so a slow read never overwrites a newer
    /// one.
    private var refreshCount = 0
    private var appliedRefresh = 0
    private var entitlementReaders = Readers<Entitlements>()

    /// The storefront the marketplace last reported, and the readers of its changes, which
    /// `PurchaseCenter+Storefront.swift` keeps.
    var reportedStorefront: MarketplaceStorefront?
    var storefrontReaders = Readers<MarketplaceStorefront>()

    /// The products being bought now, so a second tap doesn't open a second payment sheet.
    private var productsBeingBought: Set<String> = []

    /// The purchases being handled now, which a later report of the same purchase waits for, and the state each
    /// purchase was in when it was last handled and finished since this object was made, which decides whether a
    /// report is news. `PurchaseCenter+Handling.swift` keeps both.
    var handling: [UInt64: Task<Void, Never>] = [:]
    var handled = HandledPurchases()

    /// Creates a purchase center. Nothing happens until ``start()``.
    ///
    /// - Parameters:
    ///   - marketplace: Where products are sold: ``AppStoreMarketplace`` in the app, ``InMemoryMarketplace`` in tests.
    ///   - log: Where to write what happens, under the "purchases" category. Product, purchase and group identifiers
    ///     are redacted.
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
        stopwatch = Stopwatch(clock)
        self.handle = handle
    }

    deinit {
        for listener in listeners {
            listener.cancel()
        }
        expiryWatch?.cancel()
        entitlementReaders.finish()
        storefrontReaders.finish()
    }

    // MARK: Starting

    /// Starts listening for purchases that arrive outside a call to ``purchase(_:options:)``, for changes of a
    /// subscription's state and for changes of the storefront, reads the entitlements, handles and finishes the
    /// purchases left unfinished, and watches for subscription periods to end.
    ///
    /// Call it as early as possible at launch, so no purchase waits. Calling it again while started does nothing.
    public func start() async {
        guard !isStarted else {
            log.debug("Listening for purchases already: the start does nothing")
            return
        }
        isStarted = true
        startCount += 1
        let start = startCount
        let updates = await marketplace.updates()
        let subscriptions = await marketplace.subscriptionUpdates()
        let storefronts = await marketplace.storefrontUpdates()
        guard isStarted, start == startCount else {
            log.debug("Stopped while the start waited for the marketplace: not listening")
            return
        }
        listeners = purchaseListeners(for: updates) + [
            Task { [weak self] in
                for await subscription in subscriptions {
                    await self?.receive(subscription)
                }
            },
            Task { [weak self] in
                for await storefront in storefronts {
                    await self?.receive(storefront)
                }
            }
        ]
        log.info("Started listening for purchases")
        await catchUpWithMarketplace()
    }

    /// Stops listening for purchases, subscription changes and storefront changes, and watching for subscription
    /// periods to end. The entitlements stay as they were last read, without subscriptions whose period ends
    /// meanwhile. A purchase that arrived and waits its turn for `handle` stays unfinished, and goes to `handle` at the
    /// next ``start()`` or ``restore()``; one being handled now is finished as usual.
    public func stop() {
        guard isStarted else {
            log.debug("Not listening for purchases: the stop does nothing")
            return
        }
        isStarted = false
        // A start still waiting for the marketplace has no listeners yet, and won't make them.
        let wasListening = !listeners.isEmpty
        for listener in listeners {
            listener.cancel()
        }
        listeners = []
        expiryWatch?.cancel()
        expiryWatch = nil
        if wasListening {
            log.info("Stopped listening for purchases")
        } else {
            log.info("Stopped before listening for purchases")
        }
    }

    // MARK: Purchasing

    /// Asks the person to buy a product, showing the marketplace's payment sheet.
    ///
    /// A verified purchase goes to `handle` and is finished before this returns, and a product that lasts is already
    /// in ``entitlements``. When `handle` throws, the purchase is still ``PurchaseOutcome/purchased(_:)``, since the
    /// person paid: it stays unfinished and goes to `handle` again at the next ``start()`` or ``restore()``.
    ///
    /// A move to another subscription in the same group that starts at the next renewal, such as a downgrade, ends
    /// as ``PurchaseOutcome/scheduled(_:)``: the marketplace answers with the current subscription's purchase, which
    /// was handled when it was bought. Any other answer with a purchase of another product is logged as a warning
    /// and, verified, handled like any purchase: the outcome carries the purchase the marketplace signed. A second
    /// purchase of a product while one is under way, as from a double tap, fails with
    /// ``PurchaseError/purchaseInProgress`` without asking the marketplace.
    ///
    /// - Parameters:
    ///   - product: The product, as ``products(for:)`` returned it.
    ///   - options: How many to buy, the app's account identifier to tie the purchase to, and the offer to buy a
    ///     subscription with, which must be one the product lists.
    /// - Returns: How the purchase ended.
    public func purchase(
        _ product: MarketplaceProduct,
        options: PurchaseOptions = PurchaseOptions()
    ) async -> PurchaseOutcome {
        if let refusal = refusal(of: product, options: options) {
            return .failed(refusal)
        }
        productsBeingBought.insert(product.id)
        defer { productsBeingBought.remove(product.id) }
        log.info("Asked to buy \(redacted: product.id)")
        let response: PurchaseResponse
        do {
            response = try await marketplace.purchase(product.id, options: options)
        } catch .cancelled {
            log.info("Buying \(redacted: product.id) was cancelled")
            return .cancelled
        } catch {
            log.write("Couldn't buy \(redacted: product.id): \(error)", at: error.logLevel)
            return .failed(error)
        }
        return await settle(response, of: product)
    }

    /// Why a purchase is turned down before the marketplace is asked, logged; nil when it can go ahead.
    private func refusal(of product: MarketplaceProduct, options: PurchaseOptions) -> PurchaseError? {
        if options.quantity < 1 {
            log.warning("Turned down buying \(redacted: product.id): a quantity of less than one")
            return .invalidQuantity
        }
        if let offer = options.offer, !product.lists(offer) {
            log.warning("Turned down buying \(redacted: product.id): an offer it doesn't list")
            return .offerUnavailable
        }
        if productsBeingBought.contains(product.id) {
            log.warning("Turned down buying \(redacted: product.id): a purchase of it is under way")
            return .purchaseInProgress
        }
        return nil
    }

    /// What the marketplace's answer to a purchase of `product` comes to: a verified purchase is handled, finished
    /// and read into the entitlements first.
    private func settle(_ response: PurchaseResponse, of product: MarketplaceProduct) async -> PurchaseOutcome {
        switch response {
        case .pending:
            log.info("Purchase of \(redacted: product.id) is waiting for approval")
            return .pending
        case .cancelled:
            log.info("Buying \(redacted: product.id) was cancelled")
            return .cancelled
        case .completed(.unverified(let purchase)):
            log.error("Purchase \(redacted: purchase.id) of \(redacted: product.id) failed verification")
            return .failed(.verificationFailed)
        case .completed(.verified(let purchase)) where product.isChangeAtRenewal(answeredWith: purchase):
            // A downgrade answers with the current subscription's own transaction: nothing new to hand to the app.
            log.info("""
                Buying \(redacted: product.id) changes the subscription when purchase \(redacted: purchase.id) \
                renews
                """)
            await refreshEntitlements()
            return .scheduled(purchase)
        case .completed(.verified(let purchase)):
            if purchase.productID == product.id {
                log.info("Bought \(redacted: product.id) as purchase \(redacted: purchase.id)")
            } else {
                log.warning("""
                    The marketplace answered buying \(redacted: product.id) with purchase \(redacted: purchase.id) \
                    of \(redacted: purchase.productID): handled as it is
                    """)
            }
            if let expirationDate = purchase.expirationDate, expirationDate <= now() {
                // The marketplace's own clock decides what's current, so it still grants while reported.
                log.warning("""
                    Purchase \(redacted: purchase.id) ends before now by this device's clock: the clock may be wrong
                    """)
            }
            await handleAndFinish(purchase)
            await refreshEntitlements()
            return .purchased(purchase)
        }
    }
}

// What the person is entitled to: read from the marketplace, sent to readers as it changes, and read again as
// subscription periods end.
extension PurchaseCenter {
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
        let stream = entitlementReaders.add(startingWith: entitlements) { [weak self] reader in
            Task { await self?.removeEntitlementReader(reader) }
        }
        log.debug("Started a stream of entitlements: \(entitlementReaders.count) open")
        return stream
    }

    /// Reads the entitlements from the marketplace again.
    ///
    /// They're read at ``start()``, after each purchase and restore, whenever a purchase arrives, and, while
    /// started, when a subscription period ends and when the marketplace reports a change of a subscription's state,
    /// such as a billing grace period ending. Read them again when the app returns to the foreground too, to catch up
    /// on what changed while it wasn't running.
    public func refreshEntitlements() async {
        refreshCount += 1
        let refresh = refreshCount
        // The marketplace answers with what held when the read began, so the read is dated then: a period that ends
        // while it runs was running at the read, which the clock ends and the expiry watch asks about at once.
        let date = now()
        // Read in a task of its own, so a caller's cancellation can't cut the read short and drop entitlements.
        let current = await Task { [marketplace] in await marketplace.currentEntitlements() }.value
        guard refresh > appliedRefresh else {
            log.debug("A newer read of the entitlements came first: this one is dropped")
            return
        }
        appliedRefresh = refresh
        var verified: [Purchase] = []
        for entitlement in current {
            switch entitlement {
            case .verified(let purchase):
                verified.append(purchase)
            case .unverified(let purchase):
                log.warning(
                    "Left out purchase \(redacted: purchase.id) of \(redacted: purchase.productID): unverified"
                )
            }
        }
        log.info("Read the entitlements: \(verified.count) verified of \(current.count)")
        reported = Entitlements(purchases: verified)
        readDate = date
        publish()
        watchForExpiry()
    }

    // MARK: Entitlements over time

    private func publish() {
        let current = entitlements
        guard current != published else { return }
        published = current
        log.debug("The entitlements changed: \(current.purchases.count) products")
        entitlementReaders.send(current)
    }

    /// While started, waits until the next subscription period that was running at the last read ends, then reads
    /// the entitlements again: the marketplace says whether the subscription renewed, entered a grace period or
    /// ended. Replaces the wait set by the read before.
    private func watchForExpiry() {
        expiryWatch?.cancel()
        expiryWatch = nil
        guard isStarted, let expiration = reported.nextExpiration(after: readDate) else { return }
        let delay = Duration.seconds(max(0, expiration.timeIntervalSince(now())))
        log.debug("Watching for the next subscription period to end")
        expiryWatch = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                return
            }
            await self?.subscriptionPeriodEnded()
        }
    }

    private func subscriptionPeriodEnded() async {
        log.debug("A subscription period ended: reading the entitlements again")
        await refreshEntitlements()
    }

    private func removeEntitlementReader(_ reader: Int) {
        entitlementReaders.remove(reader)
        log.debug("A stream of entitlements ended: \(entitlementReaders.count) open")
    }
}
