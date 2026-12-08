/// A value the marketplace signed, and whether its signature verified on this device.
///
/// Only a verified value may grant anything. ``PurchaseCenter`` keeps verified purchases and drops the rest; a
/// ``Marketplace`` reports both, so the check stays in one place.
public enum Verification<Value: Sendable>: Sendable {
    /// The signature verified: the value is what the marketplace signed.
    case verified(Value)
    /// The signature didn't verify: the value may have been changed, and must grant nothing.
    case unverified(Value)

    /// The value, whether its signature verified or not. Read it only to log or finish it, never to grant access.
    public var unsafeValue: Value {
        switch self {
        case .verified(let value), .unverified(let value): value
        }
    }

    /// The value when its signature verified; nil otherwise.
    public var verifiedValue: Value? {
        if case .verified(let value) = self { value } else { nil }
    }
}

extension Verification: Equatable where Value: Equatable {}
extension Verification: Hashable where Value: Hashable {}
