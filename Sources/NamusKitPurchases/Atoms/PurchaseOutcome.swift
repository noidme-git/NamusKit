import Foundation

/// How a purchase ended, as ``PurchaseCenter/purchase(_:options:)`` reports it.
///
/// ```swift
/// switch await purchaseCenter.purchase(product) {
/// case .purchased: showThanks()
/// case .scheduled: showChangeStartsAtRenewal()
/// case .pending: showWaitingForApproval()
/// case .cancelled: break
/// case .failed(let error): showError(error)
/// }
/// ```
public enum PurchaseOutcome: Sendable, Hashable {
    /// The marketplace charged for it and its signature verified. The app's `handle` closure has had it, and, for a
    /// product that lasts, it's already in ``PurchaseCenter/entitlements``. When `handle` threw, the purchase stays
    /// unfinished and goes to `handle` again at the next start or restore.
    case purchased(Purchase)
    /// The person chose another subscription in the group that starts when the current one renews, as a downgrade
    /// does, or a move to the same level with a different period: nothing is charged now. The purchase is the current
    /// subscription's, which still grants until then, and ``GroupSubscription/Renewal/nextProductID`` shows the
    /// product it renews as. The new subscription arrives as a purchase when it starts.
    case scheduled(Purchase)
    /// The purchase waits for something outside the app, such as a parent's approval through Ask to Buy. If it goes
    /// through, it arrives later, handled and added to the entitlements like any other; if it's declined, nothing
    /// arrives, so don't wait for it.
    case pending
    /// The person closed the payment sheet. Nothing was charged.
    case cancelled
    /// The purchase didn't go through, or went through without a signature that verified, which grants nothing.
    case failed(PurchaseError)
}

/// Choices that go with a purchase.
public struct PurchaseOptions: Sendable, Hashable {
    /// An offer to buy a subscription with, one the product lists in its ``SubscriptionTerms``.
    ///
    /// The introductory offer needs no choice: the marketplace applies it by itself to a person who's eligible.
    public enum Offer: Sendable, Hashable {
        /// A promotional offer, with the signature the app's server made for this person and purchase, as a compact
        /// JWS. The signature is a credential: the kit never logs it.
        case promotional(id: String, signature: String)
        /// A win-back offer the person can take, as their subscription's
        /// ``GroupSubscription/Renewal/eligibleWinBackOfferIDs`` lists.
        case winBack(id: String)
    }

    /// How many to buy at once; one unless the product is a consumable.
    public var quantity: Int
    /// The app's own account identifier, a UUID, to tie the purchase to; the marketplace returns it on the purchase
    /// and its renewals.
    public var appAccountToken: UUID?
    /// The offer to buy a subscription with; nil for the usual price, or the introductory offer when eligible.
    public var offer: Offer?

    /// Creates purchase options.
    ///
    /// - Parameters:
    ///   - quantity: How many to buy at once.
    ///   - appAccountToken: The app's own account identifier to tie the purchase to.
    ///   - offer: The offer to buy a subscription with.
    public init(quantity: Int = 1, appAccountToken: UUID? = nil, offer: Offer? = nil) {
        self.quantity = quantity
        self.appAccountToken = appAccountToken
        self.offer = offer
    }
}

extension Purchase.Offer {
    /// The offer a purchase made with an offer option carries.
    init(_ offer: PurchaseOptions.Offer) {
        switch offer {
        case .promotional(let id, _): self.init(kind: .promotional, id: id)
        case .winBack(let id): self.init(kind: .winBack, id: id)
        }
    }
}

/// How a request for a refund ended.
public enum RefundRequestOutcome: Sendable, Hashable, CaseIterable {
    /// The person sent the request. The marketplace decides later; a refund arrives as a revoked purchase, which leaves
    /// the entitlements.
    case submitted
    /// The person closed the sheet without sending a request.
    case cancelled
}

extension RefundRequestOutcome {
    /// The outcome's name, for logs.
    var logName: String {
        switch self {
        case .submitted: "submitted"
        case .cancelled: "cancelled"
        }
    }
}
