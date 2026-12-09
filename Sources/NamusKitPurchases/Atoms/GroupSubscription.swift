import Foundation

/// The person's subscription in one subscription group: whether it's active, its latest purchase, and how it renews.
///
/// Read it with ``PurchaseCenter/subscription(inGroup:)`` to show the subscription's state, such as a grace period that
/// asks the person to fix their payment method:
///
/// ```swift
/// if let subscription = try await purchaseCenter.subscription(inGroup: "pro") {
///     switch subscription.state {
///     case .inGracePeriod, .inBillingRetry: showFixPaymentBanner()
///     default: break
///     }
/// }
/// ```
public struct GroupSubscription: Sendable, Hashable {
    /// Where a subscription stands.
    public enum State: Sendable, Hashable, CaseIterable {
        /// Paid up and active.
        case subscribed
        /// Renewal failed to charge, but the subscriber keeps access while the marketplace keeps trying, until the
        /// grace period ends.
        case inGracePeriod
        /// Renewal failed to charge and the marketplace keeps trying; the subscriber has no access meanwhile.
        case inBillingRetry
        /// Ended: the subscriber turned renewal off, or the marketplace stopped trying to charge.
        case expired
        /// The marketplace refunded or revoked it.
        case revoked
    }

    /// Why a subscription ended, or will end.
    public enum ExpirationReason: Sendable, Hashable, CaseIterable {
        /// The subscriber turned renewal off.
        case cancelled
        /// The marketplace couldn't charge the subscriber.
        case billingError
        /// The subscriber didn't accept a price increase.
        case priceIncreaseNotAccepted
        /// The product wasn't for sale when the subscription was due to renew.
        case productUnavailable
        /// Another reason, or one the marketplace didn't give.
        case other
    }

    /// How a subscription renews at the end of its period.
    public struct Renewal: Sendable, Hashable {
        /// Whether the subscription renews at the end of its period.
        public var willAutoRenew: Bool
        /// The product the subscription renews as, which differs from the current one when the subscriber chose
        /// another level in the same group; nil when the marketplace didn't say.
        public var nextProductID: String?
        /// When the subscription next renews; nil when it won't.
        public var renewalDate: Date?
        /// Why the subscription ended, or will end; nil while it renews.
        public var expirationReason: ExpirationReason?
        /// Whether the marketplace is still trying to charge for a renewal that failed.
        public var isInBillingRetry: Bool
        /// When the grace period ends, after which a failed renewal costs the subscriber access; nil outside a grace
        /// period.
        public var gracePeriodExpirationDate: Date?
        /// The win-back offers the person can take, best first, by identifier, to show from
        /// ``SubscriptionTerms/winBackOffers``. Empty while the subscription is active, in a grace period or in
        /// billing retry, or when the marketplace offers none.
        public var eligibleWinBackOfferIDs: [String]

        /// Creates renewal details.
        ///
        /// - Parameters:
        ///   - willAutoRenew: Whether the subscription renews at the end of its period.
        ///   - nextProductID: The product the subscription renews as.
        ///   - renewalDate: When the subscription next renews.
        ///   - expirationReason: Why the subscription ended, or will end.
        ///   - isInBillingRetry: Whether the marketplace is still trying to charge.
        ///   - gracePeriodExpirationDate: When the grace period ends.
        ///   - eligibleWinBackOfferIDs: The win-back offers the person can take, best first.
        public init(
            willAutoRenew: Bool,
            nextProductID: String? = nil,
            renewalDate: Date? = nil,
            expirationReason: ExpirationReason? = nil,
            isInBillingRetry: Bool = false,
            gracePeriodExpirationDate: Date? = nil,
            eligibleWinBackOfferIDs: [String] = []
        ) {
            self.willAutoRenew = willAutoRenew
            self.nextProductID = nextProductID
            self.renewalDate = renewalDate
            self.expirationReason = expirationReason
            self.isInBillingRetry = isInBillingRetry
            self.gracePeriodExpirationDate = gracePeriodExpirationDate
            self.eligibleWinBackOfferIDs = eligibleWinBackOfferIDs
        }
    }

    /// Where the subscription stands.
    public var state: State
    /// The subscription's latest purchase: the first payment or the latest renewal.
    public var latestPurchase: Purchase
    /// How it renews; nil when the marketplace gave no renewal details.
    public var renewal: Renewal?

    /// Whether the subscriber has access: while subscribed, and through a grace period.
    public var isActive: Bool { state == .subscribed || state == .inGracePeriod }

    /// Creates a subscription.
    ///
    /// - Parameters:
    ///   - state: Where the subscription stands.
    ///   - latestPurchase: The subscription's latest purchase.
    ///   - renewal: How it renews.
    public init(state: State, latestPurchase: Purchase, renewal: Renewal? = nil) {
        self.state = state
        self.latestPurchase = latestPurchase
        self.renewal = renewal
    }

    /// How strongly the state gives access, lowest first: the order in which a person's subscriptions in one group,
    /// their own and those shared by family, are chosen from.
    var accessRank: Int {
        switch state {
        case .subscribed: 0
        case .inGracePeriod: 1
        case .inBillingRetry: 2
        case .expired: 3
        case .revoked: 4
        }
    }

    /// Whether this subscription is the better one to show of two in the same group: the one with more access, then
    /// the one whose period ends later.
    func ranksAbove(_ other: GroupSubscription) -> Bool {
        if accessRank != other.accessRank { return accessRank < other.accessRank }
        return latestPurchase.outlasts(other.latestPurchase)
    }
}

extension GroupSubscription.State {
    /// The state's name, for logs.
    var logName: String {
        switch self {
        case .subscribed: "subscribed"
        case .inGracePeriod: "inGracePeriod"
        case .inBillingRetry: "inBillingRetry"
        case .expired: "expired"
        case .revoked: "revoked"
        }
    }
}
