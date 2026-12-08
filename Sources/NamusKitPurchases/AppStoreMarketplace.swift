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
    /// Products loaded so far, by identifier, to buy without loading them again.
    private var loadedProducts: [String: Product] = [:]
    /// Transactions reported but not yet finished, by identifier, so ``finish(_:)`` can finish them.
    private var unfinishedTransactions: [UInt64: Transaction] = [:]

    /// Creates the App Store marketplace.
    ///
    /// - Parameters:
    ///   - sheets: Shows the sheets that need a window: refund requests and offer codes.
    ///   - log: Where to write why a signature didn't verify, under the "app-store" category.
    public init(sheets: Sheets = Sheets(), log: Log = .disabled) {
        var log = log
        log.category = "app-store"
        self.sheets = sheets
        self.log = log
    }

    /// Whether the person can make payments on this device.
    public var canMakePayments: Bool {
        AppStore.canMakePayments
    }

    /// The products with the given identifiers, in the order asked for, leaving out those the App Store doesn't
    /// sell in the person's storefront.
    public func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        let found: [Product]
        do {
            found = try await Product.products(for: ids)
        } catch {
            throw PurchaseError(error)
        }
        var mapped: [String: MarketplaceProduct] = [:]
        for product in found {
            loadedProducts[product.id] = product
            mapped[product.id] = await MarketplaceProduct(product)
        }
        return ids.compactMap { mapped[$0] }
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
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase(options: storeOptions)
        } catch {
            throw PurchaseError(error)
        }
        switch result {
        case .success(let verification):
            return .completed(remember(verification))
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            throw .unexpected(domain: "StoreKit.Product.PurchaseResult", code: 0)
        }
    }

    /// Transactions as StoreKit reports them outside a purchase, including, at launch, those left unfinished.
    public func updates() -> AsyncStream<Verification<Purchase>> {
        AsyncStream { continuation in
            let task = Task { [weak self] in
                for await update in Transaction.updates {
                    guard let self else { break }
                    continuation.yield(await self.remember(update))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// The latest transaction of each product the person may be entitled to.
    public func currentEntitlements() async -> [Verification<Purchase>] {
        var entitlements: [Verification<Purchase>] = []
        for await entitlement in Transaction.currentEntitlements {
            entitlements.append(verification(of: entitlement))
        }
        return entitlements
    }

    /// Transactions not yet finished.
    public func unfinishedPurchases() async -> [Verification<Purchase>] {
        var unfinished: [Verification<Purchase>] = []
        for await transaction in Transaction.unfinished {
            unfinished.append(remember(transaction))
        }
        return unfinished
    }

    /// Finishes the purchase's transaction, so StoreKit stops reporting it as unfinished.
    public func finish(_ purchase: Purchase) async {
        if let transaction = unfinishedTransactions.removeValue(forKey: purchase.id) {
            await transaction.finish()
            return
        }
        for await unfinished in Transaction.unfinished where unfinished.unsafePayloadValue.id == purchase.id {
            await unfinished.unsafePayloadValue.finish()
            return
        }
    }

    /// Syncs the person's transactions with the App Store, which may ask them to sign in.
    public func sync() async throws(PurchaseError) {
        do {
            try await AppStore.sync()
        } catch {
            throw PurchaseError(error)
        }
    }

    /// The person's subscriptions in a subscription group, with their renewal details.
    public func subscriptions(inGroup groupID: String) async throws(PurchaseError) -> [Verification<GroupSubscription>] {
        let statuses: [Product.SubscriptionInfo.Status]
        do {
            statuses = try await Product.SubscriptionInfo.status(for: groupID)
        } catch {
            throw PurchaseError(error)
        }
        return statuses.map { status in
            let transaction = verification(of: status.transaction)
            let renewal: GroupSubscription.Renewal?
            let renewalVerified: Bool
            switch status.renewalInfo {
            case .verified(let info):
                renewal = GroupSubscription.Renewal(info)
                renewalVerified = true
            case .unverified(let info, let error):
                log.warning("A subscription's renewal details failed verification: \(error)")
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
        guard let requestRefund = sheets.requestRefund else { throw .unsupported }
        do {
            switch try await requestRefund(purchase.id) {
            case .success: return .submitted
            case .userCancelled: return .cancelled
            @unknown default: return .cancelled
            }
        } catch {
            throw PurchaseError(error)
        }
    }

    /// Shows the offer code sheet through ``Sheets/redeemOfferCode``.
    public func redeemOfferCode() async throws(PurchaseError) {
        guard let redeemOfferCode = sheets.redeemOfferCode else { throw .unsupported }
        do {
            try await redeemOfferCode()
        } catch {
            throw PurchaseError(error)
        }
    }

    // MARK: Helpers

    private func loadedProduct(_ productID: String) async throws(PurchaseError) -> Product {
        if let product = loadedProducts[productID] { return product }
        _ = try await products(for: [productID])
        guard let product = loadedProducts[productID] else { throw .productUnavailable }
        return product
    }

    /// Maps a transaction, keeping it to finish later.
    private func remember(_ result: VerificationResult<Transaction>) -> Verification<Purchase> {
        let transaction = result.unsafePayloadValue
        unfinishedTransactions[transaction.id] = transaction
        return verification(of: result)
    }

    private func verification(of result: VerificationResult<Transaction>) -> Verification<Purchase> {
        switch result {
        case .verified(let transaction):
            return .verified(Purchase(transaction))
        case .unverified(let transaction, let error):
            log.warning("Transaction \(redacted: transaction.id) failed verification: \(error)")
            return .unverified(Purchase(transaction))
        }
    }
}
