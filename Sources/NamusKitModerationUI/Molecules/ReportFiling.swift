import Foundation
import NamusKitModeration
import NamusKitUI

/// Files what a person reports from NamusKitUI's report sheet through the app's `ReportDesk`: the reasons the form
/// offers for a kind of subject, from the operator's catalogue, and the report the person's choice and words become.
///
/// Make one beside the desk, and give the sheet its reasons and its filing, whatever the person reports from: a
/// person's safety menu, an item's menu or a message's.
///
/// ```swift
/// let filing = ReportFiling(desk: desk)
///
/// listingRow
///     .reportSheet(
///         item: $reported,
///         question: Text("Why are you reporting this listing?"),
///         reasons: filing.reasons(catalogue, for: .item)
///     ) { subject, reasonID, details in
///         try await filing.file(subject, reasonID: reasonID, details: details)
///     }
/// ```
///
/// It adds no presenter and no receipt: the sheet asks and says how a report went, the desk checks the report against
/// its catalogue and limits, keeps its ticket and sends it, and the ticket comes back to the app.
public struct ReportFiling: Sendable {
    private let desk: ReportDesk
    private let now: @Sendable () -> Date

    /// Creates filing through `desk`.
    ///
    /// - Parameters:
    ///   - desk: The desk every report goes through, started by the app.
    ///   - now: The date now, which each report is dated by.
    public init(desk: ReportDesk, now: @escaping @Sendable () -> Date = { Date() }) {
        self.desk = desk
        self.now = now
    }

    /// The reasons the report form offers for a kind of subject, as the catalogue lists them: the pinned ones first,
    /// then the rest of its first list, then each group's, in the catalogue's order.
    ///
    /// - Parameters:
    ///   - catalogue: The operator's catalogue, such as the desk's.
    ///   - kind: The kind of subject reported.
    public func reasons(_ catalogue: ReportCatalogue, for kind: ReportSubject.Kind) -> [ReportForm.Reason] {
        let listed = catalogue.reasons(for: kind)
        return (listed.first + listed.groups.flatMap(\.reasons)).map(ReportForm.Reason.init)
    }

    /// Files a report on `subject` for the reason the person chose, with what they wrote, and gives back its ticket,
    /// waiting to be sent, with its number.
    ///
    /// - Parameters:
    ///   - subject: What the person reports, such as the report sheet's item.
    ///   - reasonID: The identifier of the reason they chose, as the report form gives it.
    ///   - details: What they wrote, as the form gives it; empty for nothing.
    /// - Returns: The desk's ticket for the report, or for the one it repeats.
    /// - Throws: `ModerationError.unknownReason` for a reason the desk's catalogue doesn't list for the subject's
    ///   kind; otherwise what `ReportDesk.file(_:)` throws.
    @discardableResult
    public func file(
        _ subject: ReportSubject,
        reasonID: String,
        details: String
    ) async throws(ModerationError) -> ReportTicket {
        guard let reason = ReportCatalogue.Reason.ID(rawValue: reasonID) else {
            throw .unknownReason
        }
        return try await desk.file(Report(subject: subject, reasonID: reason, details: details, creationDate: now()))
    }
}
