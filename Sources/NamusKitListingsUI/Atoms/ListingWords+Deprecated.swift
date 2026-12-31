import Foundation
import NamusKitListings
import NamusKitModerationUI
import NamusKitUI

// The report reasons the listings' words held in 0.1.0, kept for one minor: a listing is reported through the app's
// report desk now, with the reasons its catalogue lists for items, of which `reportCatalogue(locale:)` is the kit's.
extension ListingWords {
    /// The reasons a person may report a listing for, as the report form offers them: the kit's report catalogue's
    /// reasons for items, unless the app gave its own.
    @available(*, deprecated, message: "Offer the reasons ReportFiling lists from the desk's catalogue for items.")
    public var reportReasons: [ReportForm.Reason] {
        get {
            replacedReportReasons
                ?? ListingWords.reportCatalogue().reasons(for: .item).first.map(ReportForm.Reason.init)
        }
        set { replacedReportReasons = newValue }
    }

    /// Creates the words with the app's report reasons, taking the standard ones for any group not given.
    ///
    /// - Parameters:
    ///   - state: What each state is called.
    ///   - move: What each move's button says; nil for a move with no word.
    ///   - fieldName: What each field a listing always has is called.
    ///   - problem: What each problem says.
    ///   - reportReasons: The reasons a listing may be reported for.
    ///   - alerts: How often a saved search alerts.
    ///   - period: A price's period, as an option.
    ///   - savingFailed: What a saved heart that couldn't change says.
    @available(*, deprecated, message: "Give the desk a catalogue, such as ListingWords.reportCatalogue(), instead.")
    public init(
        state: @escaping @Sendable (Listing.State, Listing.Closing.Outcome?) -> LocalizedStringResource
            = Standard.state,
        move: @escaping @Sendable (Listing.Move) -> LocalizedStringResource? = Standard.move,
        fieldName: @escaping @Sendable (ListingField) -> LocalizedStringResource = Standard.fieldName,
        problem: @escaping @Sendable (ListingProblem) -> LocalizedStringResource = Standard.problem,
        reportReasons: [ReportForm.Reason],
        alerts: @escaping @Sendable (SavedSearch.Alerts) -> LocalizedStringResource = Standard.alerts,
        period: @escaping @Sendable (Listing.Pricing.Period) -> LocalizedStringResource = Standard.period,
        savingFailed: @escaping @Sendable (Bool, ListingsError) -> LocalizedStringResource = Standard.savingFailed
    ) {
        self.init(
            state: state, move: move, fieldName: fieldName, problem: problem, alerts: alerts, period: period,
            savingFailed: savingFailed
        )
        replacedReportReasons = reportReasons
    }
}
