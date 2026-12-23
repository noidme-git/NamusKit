import Foundation
import NamusKitListings
import NamusKitUI

extension Quota {
    /// What `allowance` leaves, as a quota meter shows it: unlimited where it grants any number, else what's left of
    /// what it grants, with the date it renews and the date it ends, where it does.
    ///
    /// Pure value code: it writes nothing to the log.
    ///
    /// - Parameter allowance: The allowance, as the backend last gave it.
    public init(_ allowance: Allowance) {
        guard let granted = allowance.granted, let remaining = allowance.remaining else {
            self = .unlimited
            return
        }
        self = .limited(
            remaining: remaining,
            total: granted,
            renewalDate: allowance.renewalDate,
            endDate: allowance.endDate
        )
    }
}
