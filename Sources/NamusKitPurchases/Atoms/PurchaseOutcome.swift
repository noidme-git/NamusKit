import Foundation

/// How a purchase ended, as ``PurchaseCenter/purchase(_:options:)`` reports it.
///
/// ```swift
/// switch await purchaseCenter.purchase(product) {
/// case .purchased: showThanks()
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
    /// The purchase waits for something outside the app, such as a parent's approval through Ask to Buy. If it goes
    /// through, it arrives later, handled and added to the entitlements like any other.
    case pending
    /// The person closed the payment sheet. Nothing was charged.
    case cancelled
    /// The purchase didn't go through, or went through without a signature that verified, which grants nothing.
    case failed(PurchaseError)
}

/// Choices that go with a purchase.
public struct PurchaseOptions: Sendable, Hashable {
    /// How many to buy at once; one unless the product is a consumable.
    public var quantity: Int
    /// The app's own account identifier, a UUID, to tie the purchase to; the marketplace returns it on the purchase
    /// and its renewals.
    public var appAccountToken: UUID?

    /// Creates purchase options.
    ///
    /// - Parameters:
    ///   - quantity: How many to buy at once.
    ///   - appAccountToken: The app's own account identifier to tie the purchase to.
    public init(quantity: Int = 1, appAccountToken: UUID? = nil) {
        self.quantity = quantity
        self.appAccountToken = appAccountToken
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
