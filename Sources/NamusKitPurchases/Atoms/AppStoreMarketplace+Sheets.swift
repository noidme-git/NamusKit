import StoreKit

// The App Store sheets an app's interface shows for the marketplace: a value nested in the marketplace's namespace, so
// it sits with the atoms.

extension AppStoreMarketplace {
    /// Shows the App Store sheets that need a window, which the app's interface supplies.
    ///
    /// Find the window when the sheet is asked for, as it can change while the app runs:
    ///
    /// ```swift
    /// let sheets = AppStoreMarketplace.Sheets(
    ///     requestRefund: { transactionID in
    ///         try await Transaction.beginRefundRequest(for: transactionID, in: try activeWindowScene())
    ///     },
    ///     redeemOfferCode: {
    ///         try await AppStore.presentOfferCodeRedeemSheet(in: try activeWindowScene())
    ///     }
    /// )
    /// ```
    public struct Sheets: Sendable {
        /// Shows the refund request sheet for the transaction with the given identifier, and returns how it ended.
        public var requestRefund: (@MainActor @Sendable (UInt64) async throws -> Transaction.RefundRequestStatus)?
        /// Shows the sheet for redeeming an offer code.
        public var redeemOfferCode: (@MainActor @Sendable () async throws -> Void)?

        /// Creates the sheets; a sheet left out can't be shown.
        ///
        /// - Parameters:
        ///   - requestRefund: Shows the refund request sheet for a transaction identifier.
        ///   - redeemOfferCode: Shows the sheet for redeeming an offer code.
        public init(
            requestRefund: (@MainActor @Sendable (UInt64) async throws -> Transaction.RefundRequestStatus)? = nil,
            redeemOfferCode: (@MainActor @Sendable () async throws -> Void)? = nil
        ) {
            self.requestRefund = requestRefund
            self.redeemOfferCode = redeemOfferCode
        }
    }
}
