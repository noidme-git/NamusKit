import NamusKitCore
import SwiftUI

/// What a coupon field writes to the log, under "ui.coupon-field": the buttons tapped, its status as a check starts
/// and a code applies, a refused code with the kit's reason, and a check that threw. Never the code or the app's
/// message.
struct CouponFieldEvents {
    /// The statuses the log writes.
    enum Stage: Hashable, Sendable, CaseIterable {
        /// The app is checking a code.
        case checking
        /// A code applied.
        case applied
    }

    private let log: Log

    /// The category its entries carry.
    static let category = "ui.coupon-field"

    /// Events written to `log`, under the coupon field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person asked to apply the code typed.
    func applyTapped() {
        log.info("applyTapped")
    }

    /// A person asked to remove the applied code.
    func removeTapped() {
        log.info("removeTapped")
    }

    /// The field's status is `stage`.
    func status(_ stage: Stage) {
        log.debug("status value=\(name: stage)")
    }

    /// The app refused the code, for `reason`.
    func rejected(_ reason: CouponField.Rejection) {
        log.warning("rejected reason=\(name: reason)")
    }

    /// The app's `apply` threw `error`.
    func applyFailed(_ error: any Error) {
        log.error("applyFailed error=\(error)")
    }
}
