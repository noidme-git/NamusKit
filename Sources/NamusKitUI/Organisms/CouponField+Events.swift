import NamusKitCore
import SwiftUI

/// What a coupon field writes to the log, under "ui.coupon-field": Remove tapped, a code that applies, and a refused
/// code with the kit's reason. Its field writes the checks under "ui.checked-field". Never the code or the app's
/// message.
struct CouponFieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.coupon-field"

    /// Events written to `log`, under the coupon field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person asked to remove the applied code.
    func removeTapped() {
        log.info("removeTapped")
    }

    /// The app applied the code.
    func applied() {
        log.debug("applied")
    }

    /// The app refused the code, for `reason`.
    func rejected(_ reason: CouponField.Rejection) {
        log.warning("rejected reason=\(name: reason)")
    }
}
