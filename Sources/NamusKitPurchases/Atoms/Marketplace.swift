/// The marketplace an app sells through: it lists products, takes payments and reports the person's purchases.
///
/// ``PurchaseCenter`` works through this protocol and adds the rules on top: only verified purchases grant, each is
/// handled before it's finished, and entitlements are kept current. Pass ``AppStoreMarketplace`` in the app and
/// ``InMemoryMarketplace`` in tests and previews.
///
/// A marketplace reports what it's told, verified or not, and decides nothing: implement one to sell through
/// another channel.
public protocol Marketplace: Sendable {
    /// Whether the person can make payments on this device; false when, for example, Screen Time restricts purchases.
    var canMakePayments: Bool { get async }

    /// The products with the given identifiers, leaving out those the marketplace doesn't sell in the person's
    /// storefront.
    ///
    /// - Parameter ids: The products' identifiers, once each.
    /// - Returns: The products found, in any order: ``PurchaseCenter`` puts them in the order asked for.
    func products(for ids: [String]) async throws(PurchaseError) -> [MarketplaceProduct]

    /// Asks the person to buy a product, showing the marketplace's payment sheet.
    ///
    /// - Parameters:
    ///   - productID: The product's identifier.
    ///   - options: Choices that go with the purchase.
    /// - Returns: The marketplace's answer.
    func purchase(_ productID: String, options: PurchaseOptions) async throws(PurchaseError) -> PurchaseResponse

    /// Purchases that arrive outside a call to ``purchase(_:options:)``: renewals, refunds, approved Ask to Buy
    /// requests, redeemed offer codes, and purchases made on the person's other devices.
    ///
    /// Each call returns a new sequence, which ends when its task is cancelled.
    func updates() async -> AsyncStream<Verification<Purchase>>

    /// What the person is entitled to now, verified or not: of each non-consumable and auto-renewable subscription,
    /// the latest purchase the person bought and, beside it, the latest shared with them by family; and every
    /// purchase of a non-renewing subscription that hasn't been refunded or revoked.
    ///
    /// Report the person's own purchase and a family-shared one of the same product side by side: when the buyer
    /// stops sharing, the App Store revokes only the shared one, and the person's own must stay. The marketplace
    /// decides what's current: report an auto-renewable subscription while it grants access, including through a
    /// billing grace period after its expiration date, and leave it out once it has expired. ``PurchaseCenter``
    /// keeps every verified purchase reported here, whatever its expiration date, and drops a subscription by the
    /// clock only when its period ends after the read.
    func currentEntitlements() async -> [Verification<Purchase>]

    /// Purchases not yet finished: those the app may not have delivered.
    func unfinishedPurchases() async -> [Verification<Purchase>]

    /// Tells the marketplace the app delivered the purchase, so it isn't reported as unfinished again.
    ///
    /// - Parameter purchase: The purchase.
    func finish(_ purchase: Purchase) async

    /// Brings the person's purchases up to date with the marketplace, which may ask them to sign in.
    func sync() async throws(PurchaseError)

    /// The person's subscriptions in a subscription group: their own and any shared by family.
    ///
    /// - Parameter groupID: The subscription group's identifier.
    /// - Returns: Each subscription, verified or not.
    func subscriptions(inGroup groupID: String) async throws(PurchaseError) -> [Verification<GroupSubscription>]

    /// Shows the marketplace's sheet for asking for a refund of a purchase.
    ///
    /// - Parameter purchase: The purchase to refund.
    /// - Returns: Whether the person sent the request.
    func requestRefund(for purchase: Purchase) async throws(PurchaseError) -> RefundRequestOutcome

    /// Shows the marketplace's sheet for redeeming an offer code. A redeemed code arrives through ``updates()``.
    func redeemOfferCode() async throws(PurchaseError)

    /// Changes of the person's subscriptions that come without a purchase, such as a billing grace period ending,
    /// billing retry starting or stopping, or renewal being turned off, verified or not: each subscription whose state
    /// or renewal details changed.
    ///
    /// Each call returns a new sequence, which ends when its task is cancelled. ``PurchaseCenter`` reads the
    /// entitlements again on each.
    func subscriptionUpdates() async -> AsyncStream<Verification<GroupSubscription>>

    /// The person's storefront now, when the marketplace knows it, then again each time it changes.
    ///
    /// Each call returns a new sequence, which ends when its task is cancelled. It may report the same storefront more
    /// than once; ``PurchaseCenter`` passes on only changes. A marketplace that keeps products it loaded, to buy them
    /// without loading them again, loads again before a purchase a product loaded in another storefront than the
    /// current one, whose price and availability no longer hold, whether or not anyone reads this sequence.
    func storefrontUpdates() async -> AsyncStream<MarketplaceStorefront>
}

/// What a marketplace answered when asked for a purchase.
public enum PurchaseResponse: Sendable, Hashable {
    /// The marketplace charged for it and signed the purchase, whose signature may or may not verify. For a move to
    /// another subscription in the group that starts at the next renewal, such as a downgrade, it's the current
    /// subscription's purchase, as the App Store answers.
    case completed(Verification<Purchase>)
    /// The purchase waits for approval; if approved, it arrives through ``Marketplace/updates()``.
    case pending
    /// The person closed the payment sheet.
    case cancelled
}
