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
    /// Shows the App Store sheets that need a window, which the app's interface supplies.
    ///
    /// Find the window when the sheet is asked for, as it can change while the app runs:
    ///
    /// ```swift
    /// let sheets = AppStoreMarketplace.Sheets(
    ///     requestRefund: { transactionID in
    ///         try await Transaction.beginRefundRequest(for: transactionID, in: try activeWindowScene())
    ///     },
    ///     redeemOfferCode: {
    ///         try await AppStore.presentOfferCodeRedeemSheet(in: try activeWindowScene())
    ///     }
    /// )
    /// ```
    public struct Sheets: Sendable {
        /// Shows the refund request sheet for the transaction with the given identifier, and returns how it ended.
        public var requestRefund: (@MainActor @Sendable (UInt64) async throws -> Transaction.RefundRequestStatus)?
        /// Shows the sheet for redeeming an offer code.
        public var redeemOfferCode: (@MainActor @Sendable () async throws -> Void)?

        /// Creates the sheets; a sheet left out can't be shown.
        ///
        /// - Parameters:
        ///   - requestRefund: Shows the refund request sheet for a transaction identifier.
        ///   - redeemOfferCode: Shows the sheet for redeeming an offer code.
        public init(
            requestRefund: (@MainActor @Sendable (UInt64) async throws -> Transaction.RefundRequestStatus)? = nil,
            redeemOfferCode: (@MainActor @Sendable () async throws -> Void)? = nil
        ) {
            self.requestRefund = requestRefund
            self.redeemOfferCode = redeemOfferCode
        }
    }

    private let sheets: Sheets
    private let log: Log
    /// Products loaded so far, by identifier, to buy without loading them again, and the storefront they were loaded
    /// in, once one was reported: a change of storefront drops them.
    private var loadedProducts: [String: Product] = [:]
    private var productsStorefrontID: String?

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
        let found: [Product]
        do {
            found = try await Product.products(for: ids)
        } catch {
            throw failure(error) { "Couldn't load \(ids.count) products: \($0), so \($1)" }
        }
        for product in found {
            loadedProducts[product.id] = product
        }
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
        var storeOptions: Set<Product.PurchaseOption> = [.quantity(options.quantity)]
        if let token = options.appAccountToken {
            storeOptions.insert(.appAccountToken(token))
        }
        switch options.offer {
        case .promotional(let offerID, let signature):
            storeOptions.formUnion(Product.PurchaseOption.promotionalOffer(offerID, compactJWS: signature))
        case .winBack(let offerID):
            guard let offer = product.subscription?.winBackOffers.first(where: { $0.id == offerID }) else {
                log.debug("The App Store lists no such win-back offer for \(redacted: productID)")
                throw .offerUnavailable
            }
            storeOptions.insert(.winBackOffer(offer))
        case nil:
            break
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

    /// The latest transaction of each product the person may be entitled to, and every standing transaction of a
    /// non-renewing subscription.
    ///
    /// StoreKit's current entitlements hold only the latest transaction of each non-renewing subscription, so the
    /// earlier ones, which may still run, are read from the transaction history.
    public func currentEntitlements() async -> [Verification<Purchase>] {
        var entitlements: [Verification<Purchase>] = []
        for await entitlement in Transaction.currentEntitlements {
            entitlements.append(verification(of: entitlement))
        }
        var nonRenewing: [Verification<Purchase>] = []
        for await transaction in Transaction.all where transaction.unsafePayloadValue.productType == .nonRenewable {
            nonRenewing.append(verification(of: transaction))
        }
        let merged = entitlements.mergingNonRenewingPurchases(from: nonRenewing)
        log.debug("""
            Read \(entitlements.count) current entitlements and \(nonRenewing.count) non-renewing transactions from \
            StoreKit
            """)
        return merged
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
    public func sync() async throws(PurchaseError) {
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
        return statuses.map { status in
            let transaction = verification(of: status.transaction)
            let renewal: GroupSubscription.Renewal?
            let renewalVerified: Bool
            switch status.renewalInfo {
            case .verified(let info):
                renewal = GroupSubscription.Renewal(info)
                renewalVerified = true
            case .unverified(let info, let error):
                log.debug("A subscription's renewal details failed verification: \(error)")
                renewal = GroupSubscription.Renewal(info)
                renewalVerified = false
            }
            let subscription = GroupSubscription(
                state: GroupSubscription.State(status.state),
                latestPurchase: transaction.unsafeValue,
                renewal: renewal
            )
            if case .verified = transaction, renewalVerified {
                return .verified(subscription)
            }
            return .unverified(subscription)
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

// The storefront: StoreKit's reports passed on, and the products loaded in an earlier one dropped.
extension AppStoreMarketplace {
    // MARK: Storefront

    /// The current storefront, then each one StoreKit reports. Products loaded in an earlier storefront are dropped,
    /// to be loaded again in the new one before they're bought.
    public func storefrontUpdates() -> AsyncStream<MarketplaceStorefront> {
        log.debug("Listening to StoreKit's storefront updates")
        let log = log
        return AsyncStream { continuation in
            let task = Task { [weak self] in
                if let current = await Storefront.current {
                    await self?.storefrontReported(current)
                    continuation.yield(MarketplaceStorefront(current))
                }
                for await storefront in Storefront.updates {
                    guard let self else { break }
                    await self.storefrontReported(storefront)
                    continuation.yield(MarketplaceStorefront(storefront))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                log.debug("Stopped listening to StoreKit's storefront updates")
            }
        }
    }

    /// Drops the products loaded in another storefront than `storefront`.
    private func storefrontReported(_ storefront: Storefront) {
        guard storefront.id != productsStorefrontID else { return }
        if productsStorefrontID != nil, !loadedProducts.isEmpty {
            log.debug("The storefront changed: dropped \(loadedProducts.count) loaded products")
            loadedProducts = [:]
        }
        productsStorefrontID = storefront.id
    }
}

// Loading a product before buying it, and turning StoreKit's errors and signed transactions into the kit's.
extension AppStoreMarketplace {
    // MARK: Helpers

    private func loadedProduct(_ productID: String) async throws(PurchaseError) -> Product {
        if let product = loadedProducts[productID] {
            log.debug("Product \(redacted: productID) is loaded already")
            return product
        }
        log.debug("Loading product \(redacted: productID) before buying it")
        _ = try await products(for: [productID])
        guard let product = loadedProducts[productID] else {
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

    private func verification(of result: VerificationResult<Transaction>) -> Verification<Purchase> {
        switch result {
        case .verified(let transaction):
            return .verified(Purchase(transaction))
        case .unverified(let transaction, let error):
            log.debug("Transaction \(redacted: transaction.id) failed verification: \(error)")
            return .unverified(Purchase(transaction))
        }
    }
}
