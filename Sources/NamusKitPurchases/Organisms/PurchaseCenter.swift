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
///   the marketplace is told it's finished: ``PurchaseEvent/purchased(_:)`` when bought or renewed, or when the
///   marketplace reverses a refund, and ``PurchaseEvent/revoked(_:)`` when refunded or revoked. When `handle` throws,
///   the purchase stays unfinished and is handled again at the next ``start()`` or ``restore()``, or when the
///   marketplace reports it again, even if that comes while the failing attempt is still running. Once `handle`
///   succeeds, the same state of a purchase isn't sent again while this object lives, even when the marketplace
///   reports it twice at once; over the app's life it can go again, as after a crash between handling and finishing
///   it, so key what `handle` does by ``Purchase/id``.
/// - **Listening starts once.** ``start()`` listens for purchases that arrive outside a call to
///   ``purchase(_:options:)``, such as renewals, refunds and purchases made on another device, and for changes of
///   the person's storefront; calling it again does nothing until ``stop()``.
/// - **Entitlements come from the device.** No server is asked: ``entitlements`` are what the marketplace reported
///   on this device at the last read, which includes a subscription in a billing grace period, without the
///   subscriptions whose period has ended since. While started, a subscription's end is watched, so
///   ``entitlementUpdates()`` hears of it when it comes.
public actor PurchaseCenter {
    let marketplace: any Marketplace
    let log: Log
    private let now: @Sendable () -> Date
    private let stopwatch: Stopwatch
    private let handle: @Sendable (PurchaseEvent) async throws -> Void

    /// Each start's number, so a start that a stop overtook while it waited doesn't start listening.
    private var startCount = 0
    private var isStarted = false
    private var listener: Task<Void, Never>?
    private var storefrontListener: Task<Void, Never>?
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
    private var entitlementReaders = Subscribers<Entitlements>()

    /// The storefront the marketplace last reported, and the readers of its changes.
    private var reportedStorefront: MarketplaceStorefront?
    private var storefrontReaders = Subscribers<MarketplaceStorefront>()

    /// The purchases being handled now, which a later report of the same purchase waits for, and whether the last
    /// event of each purchase handled and finished since this object was made was a revocation: a report that
    /// doesn't change that is skipped.
    private var handling: [UInt64: Task<Void, Never>] = [:]
    private var handledRevocations: [UInt64: Bool] = [:]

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
        listener?.cancel()
        storefrontListener?.cancel()
        expiryWatch?.cancel()
        entitlementReaders.finish()
        storefrontReaders.finish()
    }

    // MARK: Starting

    /// Starts listening for purchases that arrive outside a call to ``purchase(_:options:)`` and for changes of the
    /// storefront, handles and finishes the purchases left unfinished, reads the entitlements, and watches for
    /// subscription periods to end.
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
        let storefronts = await marketplace.storefrontUpdates()
        guard isStarted, start == startCount else {
            log.debug("Stopped while the start waited for the marketplace: not listening")
            return
        }
        listener = Task { [weak self] in
            for await update in updates {
                await self?.receive(update)
            }
        }
        storefrontListener = Task { [weak self] in
            for await storefront in storefronts {
                await self?.receive(storefront)
            }
        }
        log.info("Started listening for purchases")
        await handleUnfinished()
        await refreshEntitlements()
    }

    /// Stops listening for purchases and storefront changes, and watching for subscription periods to end. The
    /// entitlements stay as they were last read, without subscriptions whose period ends meanwhile.
    public func stop() {
        guard isStarted else {
            log.debug("Not listening for purchases: the stop does nothing")
            return
        }
        isStarted = false
        // A start still waiting for the marketplace has no listener yet, and won't make one.
        let wasListening = listener != nil
        listener?.cancel()
        listener = nil
        storefrontListener?.cancel()
        storefrontListener = nil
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
    /// was handled when it was bought.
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
        guard options.quantity >= 1 else {
            log.warning("Turned down buying \(redacted: product.id): a quantity of less than one")
            return .failed(.invalidQuantity)
        }
        if let offer = options.offer, !product.lists(offer) {
            log.warning("Turned down buying \(redacted: product.id): an offer it doesn't list")
            return .failed(.offerUnavailable)
        }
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
        case .completed(.verified(let purchase)) where purchase.productID != product.id && product.isAutoRenewable:
            // A downgrade answers with the current subscription's own transaction: nothing new to hand to the app.
            log.info("""
                Buying \(redacted: product.id) changes the subscription when purchase \(redacted: purchase.id) \
                renews
                """)
            await refreshEntitlements()
            return .scheduled(purchase)
        case .completed(.verified(let purchase)):
            log.info("Bought \(redacted: product.id) as purchase \(redacted: purchase.id)")
            await handleAndFinish(purchase)
            await refreshEntitlements()
            return .purchased(purchase)
        }
    }

    // MARK: Handling purchases

    private func receive(_ update: Verification<Purchase>) async {
        switch update {
        case .verified(let purchase):
            log.info("Purchase \(redacted: purchase.id) of \(redacted: purchase.productID) arrived")
            await handleAndFinish(purchase)
        case .unverified(let purchase):
            log.warning("Ignored purchase \(redacted: purchase.id) of \(redacted: purchase.productID): unverified")
        }
        await refreshEntitlements()
    }

    func handleUnfinished() async {
        let purchases = await marketplace.unfinishedPurchases()
        log.debug("Found \(purchases.count) unfinished purchases")
        for unfinished in purchases {
            switch unfinished {
            case .verified(let purchase):
                await handleAndFinish(purchase)
            case .unverified(let purchase):
                log.warning("Left purchase \(redacted: purchase.id) unfinished: failed verification")
            }
        }
    }

    /// Sends a verified purchase's event to `handle`, then finishes it. A purchase being handled now waits for that
    /// to end, and tries again when it ended unhandled; one whose state was already handled is skipped, so a refund
    /// and its reversal each go once.
    private func handleAndFinish(_ purchase: Purchase) async {
        let isRevocation = purchase.revocationDate != nil
        // An attempt that fails leaves the event for the next report, and this report may be that one: a restore
        // that arrives while `handle` is throwing must not end without its own attempt. Reports of one purchase are
        // handled one at a time, so its refund never overtakes its purchase.
        while let running = handling[purchase.id] {
            log.debug("Purchase \(redacted: purchase.id) is being handled already: waiting for that")
            await running.value
        }
        let lastHandled = handledRevocations[purchase.id]
        guard lastHandled != isRevocation else {
            log.debug("Purchase \(redacted: purchase.id) was handled already: skipped")
            return
        }
        if lastHandled == true {
            log.info("The refund of purchase \(redacted: purchase.id) was reversed")
        }
        // A task of its own, so a second report of the purchase can wait for it, and a caller's cancellation can't
        // stop it between handling and finishing.
        let running = Task { await self.runHandling(purchase) }
        handling[purchase.id] = running
        await running.value
    }

    /// Handles and finishes one event, then clears its entry in `handling` before the task ends, so whoever waited
    /// for it finds either the event handled or nothing running, never an attempt that has already ended.
    private func runHandling(_ purchase: Purchase) async {
        defer { handling[purchase.id] = nil }
        if let event = PurchaseEvent(purchase) {
            do {
                try await handle(event)
            } catch {
                log.error("Couldn't handle purchase \(redacted: purchase.id), left unfinished: \(error)")
                return
            }
            log.debug("Handled purchase \(redacted: purchase.id): \(public: event.logName)")
        } else {
            log.debug("Purchase \(redacted: purchase.id) was upgraded: nothing to handle")
        }
        await marketplace.finish(purchase)
        handledRevocations[purchase.id] = purchase.revocationDate != nil
        log.info("Finished purchase \(redacted: purchase.id)")
    }
}

// The person's storefront: learned at start, and sent to readers each time it changes, so the app loads products and
// prices again.
extension PurchaseCenter {
    // MARK: Storefront

    /// The person's storefront as the marketplace last reported it while started; nil before that, or when the
    /// marketplace can't tell.
    public var storefront: MarketplaceStorefront? { reportedStorefront }

    /// The storefront now, once it's known, then again each time it changes, for as long as the caller reads them.
    ///
    /// Load the products again on each change: their prices, currency and whether they're sold at all belong to the
    /// storefront they were loaded in. Each call returns a new sequence. Changes are heard while started.
    public func storefrontUpdates() -> AsyncStream<MarketplaceStorefront> {
        let stream = storefrontReaders.add(startingWith: reportedStorefront) { [weak self] reader in
            Task { await self?.removeStorefrontReader(reader) }
        }
        log.debug("Started a stream of storefronts: \(storefrontReaders.count) open")
        return stream
    }

    /// Takes a storefront the marketplace reported, passing it on when it's new.
    private func receive(_ storefront: MarketplaceStorefront) {
        guard storefront != reportedStorefront else {
            log.debug("The marketplace reported the same storefront again: no change")
            return
        }
        if reportedStorefront == nil {
            log.debug("Learned the person's storefront")
        } else {
            log.notice("The storefront changed: products and prices need loading again")
        }
        reportedStorefront = storefront
        storefrontReaders.send(storefront)
    }

    private func removeStorefrontReader(_ reader: Int) {
        storefrontReaders.remove(reader)
        log.debug("A stream of storefronts ended: \(storefrontReaders.count) open")
    }
}

// What the person is entitled to: read from the marketplace, sent to subscribers as it changes, and read again as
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
    /// started, when a subscription period ends. The marketplace alone knows when a billing grace period ends, so
    /// read them again when the app returns to the foreground.
    public func refreshEntitlements() async {
        refreshCount += 1
        let refresh = refreshCount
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
        readDate = now()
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
