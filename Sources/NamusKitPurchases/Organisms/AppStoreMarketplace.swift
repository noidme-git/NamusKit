import Foundation
import NamusKitCore
import StoreKit

/// The App Store, through StoreKit 2: the marketplace an app on Apple's platforms sells through.
///
/// Give it to ``PurchaseCenter``, which adds the rules, rather than calling it directly:
///
/// ```swift
/// let purchaseCenter = PurchaseCenter(marketplace: AppStoreMarketplace(log: log), log: log)
/// ```
///
/// It verifies each signed transaction on the device with StoreKit, and reports whether it verified; it asks no
/// server. Test it with a StoreKit configuration file in Xcode, and test the code that uses ``PurchaseCenter`` with
/// ``InMemoryMarketplace``.
///
/// The refund and offer code sheets need a window to show over, which only the app's interface has: supply them
/// through ``Sheets``, or leave them out and ``requestRefund(for:)`` and ``redeemOfferCode()`` fail with
/// ``PurchaseError/unsupported``.
public actor AppStoreMarketplace: Marketplace {
    private let sheets: Sheets
    /// Where to write what StoreKit is asked and answers, here and in `AppStoreMarketplace+Storefront.swift`.
    let log: Log
    /// Products loaded so far, to buy without loading them again, each with the storefront it was loaded in.
    private var loadedProducts = LoadedProducts<Product>()
    /// The non-renewing subscriptions met so far, whose histories a read of the entitlements reads, and whether the
    /// whole history must be read instead.
    private var nonRenewingHistory = NonRenewingHistory()

    /// Creates the App Store marketplace.
    ///
    /// - Parameters:
    ///   - sheets: Shows the sheets that need a window: refund requests and offer codes.
    ///   - log: Where to write what StoreKit is asked and answers, and why a signature didn't verify, under the
    ///     "purchases.app-store" category. These are details, written at debug: the ``PurchaseCenter`` that asked
    ///     logs each failure at its level. Product, transaction and group identifiers are redacted.
    public init(sheets: Sheets = Sheets(), log: Log = .disabled) {
        var log = log
        log.category = "purchases.app-store"
        self.sheets = sheets
        self.log = log
    }

    /// Whether the person can make payments on this device.
    public var canMakePayments: Bool {
        AppStore.canMakePayments
    }

    /// The products with the given identifiers that the App Store sells in the person's storefront, with whether
    /// the person can still take each subscription group's introductory offer, asked once per group and all groups
    /// at once.
    public func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        let found = try await loadProducts(ids)
        let groupIDs = Set(found.compactMap { $0.subscription?.subscriptionGroupID })
        let eligibleGroupIDs = await withTaskGroup(of: (String, Bool).self) { group in
            for groupID in groupIDs {
                group.addTask {
                    (groupID, await Product.SubscriptionInfo.isEligibleForIntroOffer(for: groupID))
                }
            }
            var eligible: Set<String> = []
            for await (groupID, isEligible) in group where isEligible {
                eligible.insert(groupID)
            }
            return eligible
        }
        log.debug("""
            The App Store sells \(found.count) of \(ids.count) products; \(eligibleGroupIDs.count) of \
            \(groupIDs.count) subscription groups offer an introductory offer
            """)
        return found.map { product in
            let groupID = product.subscription?.subscriptionGroupID
            return MarketplaceProduct(
                product,
                isEligibleForIntroductoryOffer: groupID.map(eligibleGroupIDs.contains) ?? false
            )
        }
    }

    /// Shows the App Store's payment sheet for a product.
    public func purchase(
        _ productID: String,
        options: PurchaseOptions
    ) async throws(PurchaseError) -> PurchaseResponse {
        let product = try await loadedProduct(productID)
        let storeOptions: Set<Product.PurchaseOption>
        do {
            storeOptions = try options.storeKitOptions(winBackOffers: product.subscription?.winBackOffers ?? [])
        } catch {
            log.debug("The App Store lists no such win-back offer for \(redacted: productID)")
            throw error
        }
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase(options: storeOptions)
        } catch {
            throw failure(error) { "The App Store couldn't sell \(redacted: productID): \($0), so \($1)" }
        }
        switch result {
        case .success(let verification):
            log.debug("The App Store sold \(redacted: productID)")
            return .completed(self.verification(of: verification))
        case .pending:
            log.debug("The App Store holds buying \(redacted: productID) for approval")
            return .pending
        case .userCancelled:
            log.debug("The person closed the App Store's payment sheet for \(redacted: productID)")
            return .cancelled
        @unknown default:
            log.debug("The App Store answered buying \(redacted: productID) in a way this kit doesn't know")
            throw .unexpected(domain: "StoreKit.Product.PurchaseResult", code: 0)
        }
    }

    /// Transactions as StoreKit reports them outside a purchase, including, at launch, those left unfinished.
    public func updates() -> AsyncStream<Verification<Purchase>> {
        log.debug("Listening to StoreKit's transaction updates")
        let log = log
        return AsyncStream { continuation in
            let task = Task { [weak self] in
                for await update in Transaction.updates {
                    guard let self else { break }
                    continuation.yield(await self.verification(of: update))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                log.debug("Stopped listening to StoreKit's transaction updates")
            }
        }
    }

    /// The latest transaction of each product the person may be entitled to, the person's own and any shared by
    /// family, and every standing transaction of a non-renewing subscription.
    ///
    /// StoreKit's current entitlements hold only the latest transaction of each non-renewing subscription, and none
    /// of one whose latest transaction was refunded, so every one, including earlier ones that may still run, is read
    /// from the transaction history StoreKit keeps on the device. The whole history is read at the first read, and at
    /// the first after ``sync()``; after that only the histories of the non-renewing subscriptions met since, in a
    /// read, a purchase or a transaction update.
    public func currentEntitlements() async -> [Verification<Purchase>] {
        var entitlements: [Verification<Purchase>] = []
        for await entitlement in Transaction.currentEntitlements {
            entitlements.append(verification(of: entitlement))
        }
        // Asked after the current entitlements, so a pass among them is read with the rest of its history.
        let part = nonRenewingHistory.partToRead
        let nonRenewing = await nonRenewingPurchases(in: part)
        nonRenewingHistory.finishRead(of: part)
        switch part {
        case .whole:
            log.debug("""
                Read \(entitlements.count) current entitlements from StoreKit, and \(nonRenewing.count) non-renewing \
                transactions from the whole history
                """)
        case .subscriptions(let productIDs):
            log.debug("""
                Read \(entitlements.count) current entitlements from StoreKit, and \(nonRenewing.count) non-renewing \
                transactions from the histories of \(productIDs.count) non-renewing subscriptions
                """)
        }
        return entitlements.mergingNonRenewingPurchases(from: nonRenewing)
    }

    /// Transactions not yet finished.
    public func unfinishedPurchases() async -> [Verification<Purchase>] {
        var unfinished: [Verification<Purchase>] = []
        for await transaction in Transaction.unfinished {
            unfinished.append(verification(of: transaction))
        }
        log.debug("Read \(unfinished.count) unfinished transactions from StoreKit")
        return unfinished
    }

    /// Finishes the purchase's verified transaction, so StoreKit stops reporting it as unfinished. Does nothing when
    /// StoreKit no longer holds it unfinished.
    ///
    /// The transaction is looked up in StoreKit's unfinished ones each time, rather than kept from when it was
    /// reported, so nothing piles up for transactions that are never finished.
    public func finish(_ purchase: Purchase) async {
        for await unfinished in Transaction.unfinished {
            guard case .verified(let transaction) = unfinished, transaction.id == purchase.id else { continue }
            await transaction.finish()
            log.debug("Finished transaction \(redacted: purchase.id) in StoreKit")
            return
        }
        log.debug("StoreKit holds transaction \(redacted: purchase.id) finished already: nothing to finish")
    }

    /// Syncs the person's transactions with the App Store, which may ask them to sign in.
    ///
    /// The next read of the entitlements reads the whole transaction history again, as a sync may bring purchases not
    /// met before, even one that fails part way.
    public func sync() async throws(PurchaseError) {
        defer { nonRenewingHistory.noteSync() }
        do {
            try await AppStore.sync()
        } catch {
            throw failure(error) { "Couldn't sync with the App Store: \($0), so \($1)" }
        }
        log.debug("Synced with the App Store")
    }

    /// The person's subscriptions in a subscription group, with their renewal details.
    public func subscriptions(
        inGroup groupID: String
    ) async throws(PurchaseError) -> [Verification<GroupSubscription>] {
        let statuses: [Product.SubscriptionInfo.Status]
        do {
            statuses = try await Product.SubscriptionInfo.status(for: groupID)
        } catch {
            throw failure(error) {
                "Couldn't read the subscriptions in group \(redacted: groupID): \($0), so \($1)"
            }
        }
        log.debug("Read \(statuses.count) subscriptions in group \(redacted: groupID) from StoreKit")
        return statuses.map { subscription(of: $0) }
    }

    /// Each subscription whose status StoreKit reports changed, such as a grace period ending or billing retry
    /// starting, which come without a transaction.
    public func subscriptionUpdates() -> AsyncStream<Verification<GroupSubscription>> {
        log.debug("Listening to StoreKit's subscription status updates")
        let log = log
        return AsyncStream { continuation in
            let task = Task { [weak self] in
                for await status in Product.SubscriptionInfo.Status.updates {
                    guard let self else { break }
                    continuation.yield(await self.subscription(of: status))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                log.debug("Stopped listening to StoreKit's subscription status updates")
            }
        }
    }

    /// Shows the refund request sheet through ``Sheets/requestRefund``.
    public func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome {
        guard let requestRefund = sheets.requestRefund else {
            log.debug("Can't show the refund sheet: the app supplied none")
            throw .unsupported
        }
        let status: Transaction.RefundRequestStatus
        do {
            status = try await requestRefund(purchase.id)
        } catch {
            throw failure(error) {
                "The refund sheet for transaction \(redacted: purchase.id) failed: \($0), so \($1)"
            }
        }
        switch status {
        case .success:
            log.debug("The refund sheet for transaction \(redacted: purchase.id) sent a request")
            return .submitted
        case .userCancelled:
            log.debug("The refund sheet for transaction \(redacted: purchase.id) was closed")
            return .cancelled
        @unknown default:
            log.notice("The refund sheet ended in a way this kit doesn't know: taken as closed")
            return .cancelled
        }
    }

    /// Shows the offer code sheet through ``Sheets/redeemOfferCode``.
    public func redeemOfferCode() async throws(PurchaseError) {
        guard let redeemOfferCode = sheets.redeemOfferCode else {
            log.debug("Can't show the offer code sheet: the app supplied none")
            throw .unsupported
        }
        do {
            try await redeemOfferCode()
        } catch {
            throw failure(error) { "The offer code sheet failed: \($0), so \($1)" }
        }
        log.debug("The offer code sheet closed")
    }
}

// Loading a product before buying it, and turning StoreKit's errors, signed transactions and subscription statuses
// into the kit's.
extension AppStoreMarketplace {
    // MARK: Helpers

    /// Loads products from the App Store, and keeps each with the storefront that was current when the load began.
    private func loadProducts(_ ids: [String]) async throws(PurchaseError) -> [Product] {
        let storefrontID = await Storefront.current?.id
        let found: [Product]
        do {
            found = try await Product.products(for: ids)
        } catch {
            throw failure(error) { "Couldn't load \(ids.count) products: \($0), so \($1)" }
        }
        loadedProducts.save(found, loadedIn: storefrontID)
        return found
    }

    /// The product to buy: the one loaded already in the current storefront, or else loaded now.
    private func loadedProduct(_ productID: String) async throws(PurchaseError) -> Product {
        let storefrontID = await Storefront.current?.id
        switch loadedProducts.lookUp(productID, in: storefrontID) {
        case .loaded(let product):
            log.debug("Product \(redacted: productID) is loaded already")
            return product
        case .notLoaded:
            log.debug("Loading product \(redacted: productID) before buying it")
        case .loadedInAnotherStorefront:
            log.debug("Product \(redacted: productID) was loaded in another storefront: loading it again")
        }
        guard let product = try await loadProducts([productID]).first(where: { $0.id == productID }) else {
            log.debug("The App Store doesn't sell \(redacted: productID) here")
            throw .productUnavailable
        }
        return product
    }

    /// The kit's error for StoreKit's `error`, noted by `describe` with StoreKit's own domain and code, which the
    /// kit's error may not keep, at debug: whoever asked, such as ``PurchaseCenter``, logs the failure at its level.
    private func failure(
        _ error: any Error,
        noting describe: (_ storeKitError: any Error, _ error: PurchaseError) -> LogMessage
    ) -> PurchaseError {
        let mapped = PurchaseError(error)
        log.debug(describe(error, mapped))
        return mapped
    }

    /// The purchases of non-renewing subscriptions in a part of StoreKit's transaction history, verified or not.
    private func nonRenewingPurchases(in part: NonRenewingHistory.Part) async -> [Verification<Purchase>] {
        var purchases: [Verification<Purchase>] = []
        switch part {
        case .whole:
            for await transaction in Transaction.all where transaction.unsafePayloadValue.productType == .nonRenewable {
                purchases.append(verification(of: transaction))
            }
        case .subscriptions(let productIDs):
            for productID in productIDs {
                for await transaction in Transaction.all(for: productID) {
                    purchases.append(verification(of: transaction))
                }
            }
        }
        return purchases
    }

    /// The kit's purchase for a transaction StoreKit signed. Every transaction StoreKit reports comes through here, so
    /// each non-renewing subscription met is noted for the next read of the entitlements.
    private func verification(of result: VerificationResult<Transaction>) -> Verification<Purchase> {
        let purchase: Verification<Purchase>
        switch result {
        case .verified(let transaction):
            purchase = .verified(Purchase(transaction, signedRepresentation: result.jwsRepresentation))
        case .unverified(let transaction, let error):
            log.debug("Transaction \(redacted: transaction.id) failed verification: \(error)")
            purchase = .unverified(Purchase(transaction, signedRepresentation: result.jwsRepresentation))
        }
        nonRenewingHistory.note(purchase.unsafeValue)
        return purchase
    }

    /// A subscription's status, whose transaction and renewal details StoreKit verifies each on its own.
    private func subscription(of status: Product.SubscriptionInfo.Status) -> Verification<GroupSubscription> {
        Verification(
            state: GroupSubscription.State(status.state),
            latestPurchase: verification(of: status.transaction),
            renewal: verification(of: status.renewalInfo)
        )
    }

    private func verification(
        of result: VerificationResult<Product.SubscriptionInfo.RenewalInfo>
    ) -> Verification<GroupSubscription.Renewal> {
        switch result {
        case .verified(let info):
            return .verified(GroupSubscription.Renewal(info))
        case .unverified(let info, let error):
            log.debug("A subscription's renewal details failed verification: \(error)")
            return .unverified(GroupSubscription.Renewal(info))
        }
    }
}
