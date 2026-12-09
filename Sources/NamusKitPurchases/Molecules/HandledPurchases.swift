import Foundation

/// The state each purchase was in when the app last handled it, and when the marketplace signed that report, which
/// decides whether a new report of a purchase is news.
///
/// A marketplace signs each report of a purchase anew: its refund, and the refund's reversal, are signed after the
/// purchase. So a report signed before the one last handled is outdated, such as an earlier copy the kit still held
/// while a later one went through, and a report in the state last handled brings nothing new. Either is skipped, so
/// each change of a purchase reaches the app once, in the order the marketplace made them.
struct HandledPurchases: Sendable {
    /// What a report says of a purchase, as far as the app is concerned.
    enum State: Sendable, Hashable {
        /// It stands: the app gives what it bought, or, for a subscription replaced by an upgrade, nothing.
        case granted
        /// The marketplace refunded or revoked it, all of it or the share given.
        case revoked(percentage: Decimal?)

        /// The state a report of `purchase` says it's in.
        init(_ purchase: Purchase) {
            self = purchase.revocationDate == nil ? .granted : .revoked(percentage: purchase.revocationPercentage)
        }
    }

    /// What to do with a report of a purchase.
    enum Verdict: Sendable, Hashable {
        /// Hand it to the app: the purchase is new, or its state changed. `reversesRefund` when the app last took the
        /// purchase back and the report gives it again.
        case handle(reversesRefund: Bool)
        /// Skip it: the app handled this state of the purchase already.
        case alreadyHandled
        /// Skip it: the marketplace signed it before the report the app last handled.
        case outdated
    }

    private struct Record: Sendable {
        var state: State
        var signedDate: Date
    }

    private var records: [UInt64: Record] = [:]

    /// What to do with this report of a purchase.
    func verdict(on purchase: Purchase) -> Verdict {
        guard let record = records[purchase.id] else { return .handle(reversesRefund: false) }
        if purchase.signedDate < record.signedDate {
            return .outdated
        }
        let state = State(purchase)
        if state == record.state {
            return .alreadyHandled
        }
        return .handle(reversesRefund: state == .granted)
    }

    /// Notes that the app has this report's state of the purchase: after it was handled, or when it was skipped as
    /// handled already, so the newest signing date is the one reports are measured against.
    mutating func record(_ purchase: Purchase) {
        let signedDate = max(purchase.signedDate, records[purchase.id]?.signedDate ?? purchase.signedDate)
        records[purchase.id] = Record(state: State(purchase), signedDate: signedDate)
    }
}
