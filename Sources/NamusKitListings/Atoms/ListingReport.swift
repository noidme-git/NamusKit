/// A person's report of a listing to the marketplace's moderators, as the kit took it before reports moved to
/// NamusKitModeration.
///
/// Report a listing through NamusKitModeration's `ReportDesk` instead: a `Report` on its ``Listing/reportSubject``,
/// for one of the operator's catalogue's reasons for items. Nothing in this kit takes this value any more.
///
/// Its details are the person's words, so they're personal data: code that logs never writes them.
@available(*, deprecated, message: "Use NamusKitModeration's ReportDesk.file(_:) on Listing.reportSubject instead.")
public struct ListingReport: Sendable, Hashable, Codable {
    /// The listing reported.
    public var listingID: Listing.ID
    /// Which of the app's reasons the person chose, by its identifier.
    public var reasonID: String
    /// What the person adds, in their words; empty when they add nothing.
    public var details: String

    /// Creates a report.
    ///
    /// - Parameters:
    ///   - listingID: The listing reported.
    ///   - reasonID: Which of the app's reasons the person chose.
    ///   - details: What the person adds; empty for nothing.
    public init(listingID: Listing.ID, reasonID: String, details: String = "") {
        self.listingID = listingID
        self.reasonID = reasonID
        self.details = details
    }
}
