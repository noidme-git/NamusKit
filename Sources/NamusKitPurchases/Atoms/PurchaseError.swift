import Foundation
import NamusKitCore

/// What went wrong with a purchase, a restore, or a request to the marketplace.
///
/// The cases say what happened, never carrying the person's details. ``isRetryable`` says whether trying again
/// might help.
public enum PurchaseError: Error, Hashable, Sendable {
    /// The product isn't for sale: its identifier is unknown, or it isn't sold in the person's storefront.
    case productUnavailable
    /// The person can't make payments on this device, such as when Screen Time restricts purchases.
    case paymentsNotAllowed
    /// The marketplace's signature on the purchase didn't verify, so it grants nothing.
    case verificationFailed
    /// The offer can't be used: the person isn't eligible, or the offer is unknown or no longer valid.
    case offerUnavailable
    /// The quantity asked for is less than one or more than the marketplace allows.
    case invalidQuantity
    /// A purchase of the same product is under way, as when the person taps Buy twice: wait for it to end.
    case purchaseInProgress
    /// A refund was already requested for this purchase.
    case refundAlreadyRequested
    /// The purchase can't be refunded through the app, such as one that isn't eligible for a refund request.
    case refundNotAllowed
    /// The person closed the marketplace's sheet without finishing, such as the sign-in sheet of a restore.
    case cancelled
    /// The device couldn't reach the marketplace.
    case networkUnavailable
    /// The marketplace couldn't do it now. Trying again later might work.
    case marketplaceUnavailable
    /// The marketplace can't do this here: on this platform, or without what the app must supply, such as the
    /// window a sheet is shown over, or the entitlement or setup the marketplace needs. Trying again won't help.
    case unsupported
    /// The system failed in a way this kit doesn't recognise. The domain and code say how, as an `NSError` would.
    case unexpected(domain: String, code: Int)

    /// Whether trying again later might succeed: when the device or the marketplace couldn't be reached.
    public var isRetryable: Bool {
        switch self {
        case .networkUnavailable, .marketplaceUnavailable: true
        default: false
        }
    }
}

extension PurchaseError: LoggableError {
    /// The case and, for ``unexpected(domain:code:)``, the domain and code that say how the system failed, such as
    /// `PurchaseError.unexpected ASDErrorDomain 500`.
    public var logDescription: String {
        switch self {
        case .unexpected(let domain, let code): "PurchaseError.unexpected \(domain) \(code)"
        case .productUnavailable: "PurchaseError.productUnavailable"
        case .paymentsNotAllowed: "PurchaseError.paymentsNotAllowed"
        case .verificationFailed: "PurchaseError.verificationFailed"
        case .offerUnavailable: "PurchaseError.offerUnavailable"
        case .invalidQuantity: "PurchaseError.invalidQuantity"
        case .purchaseInProgress: "PurchaseError.purchaseInProgress"
        case .refundAlreadyRequested: "PurchaseError.refundAlreadyRequested"
        case .refundNotAllowed: "PurchaseError.refundNotAllowed"
        case .cancelled: "PurchaseError.cancelled"
        case .networkUnavailable: "PurchaseError.networkUnavailable"
        case .marketplaceUnavailable: "PurchaseError.marketplaceUnavailable"
        case .unsupported: "PurchaseError.unsupported"
        }
    }
}

extension PurchaseError {
    /// The level a log writes this error at: info when the person closed a sheet, a warning when the request was
    /// turned down for a reason the app can show, and an error when the marketplace or the system failed.
    var logLevel: LogLevel {
        switch self {
        case .cancelled:
            .info
        case .productUnavailable, .paymentsNotAllowed, .offerUnavailable, .invalidQuantity, .purchaseInProgress,
             .refundAlreadyRequested, .refundNotAllowed:
            .warning
        case .verificationFailed, .networkUnavailable, .marketplaceUnavailable, .unsupported, .unexpected:
            .error
        }
    }
}
