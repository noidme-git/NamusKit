// What a test tells the in-memory marketplace: how to answer a purchase, and which requests to fail or hold. Values
// nested in the marketplace's namespace, so they sit with the atoms.

extension InMemoryMarketplace {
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
        /// ``purchase(_:options:)``, which can be held but fails only as ``setPurchaseBehavior(_:)`` sets.
        case purchase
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
}
