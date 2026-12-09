import Foundation
@testable import NamusKitPurchases

/// A marketplace that passes each request on to an in-memory one, changing only what a test asks for: products in the
/// reverse of the order asked for, as a marketplace that ignores the order might; one answer to every purchase, as a
/// marketplace that answers oddly might; and a count of the reads of the unfinished purchases, so a test knows when a
/// restore has moved on to handling them.
struct WrappedMarketplace: Marketplace {
    let base: InMemoryMarketplace
    /// Whether products come in the reverse of the order asked for.
    let reversesProducts: Bool
    /// The answer to every purchase; nil to pass purchases on.
    let purchaseAnswer: PurchaseResponse?
    private let unfinishedReads = Counter()

    init(_ base: InMemoryMarketplace, reversesProducts: Bool = false, purchaseAnswer: PurchaseResponse? = nil) {
        self.base = base
        self.reversesProducts = reversesProducts
        self.purchaseAnswer = purchaseAnswer
    }

    /// How many times ``unfinishedPurchases()`` was called.
    var unfinishedReadCount: Int { unfinishedReads.value }

    var canMakePayments: Bool {
        get async { await base.canMakePayments }
    }

    func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct] {
        let products = try await base.products(for: ids)
        return reversesProducts ? products.reversed() : products
    }

    func purchase(_ productID: String, options: PurchaseOptions) async throws(PurchaseError) -> PurchaseResponse {
        if let purchaseAnswer {
            return purchaseAnswer
        }
        return try await base.purchase(productID, options: options)
    }

    func updates() async -> AsyncStream<Verification<Purchase>> { await base.updates() }

    func currentEntitlements() async -> [Verification<Purchase>] { await base.currentEntitlements() }

    func unfinishedPurchases() async -> [Verification<Purchase>] {
        let unfinished = await base.unfinishedPurchases()
        unfinishedReads.increment()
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

    func subscriptionUpdates() async -> AsyncStream<Verification<GroupSubscription>> {
        await base.subscriptionUpdates()
    }

    func storefrontUpdates() async -> AsyncStream<MarketplaceStorefront> { await base.storefrontUpdates() }
}
