import NamusKitModeration
import NamusKitUI
import SwiftUI

extension ReportForm.Reason {
    /// The reason as the report form offers it, from the operator's catalogue: its identifier, which the desk checks a
    /// report against, its title as the catalogue gives it, already in the person's language, and whether a report for
    /// it needs details.
    ///
    /// The title is shown as it is, never looked up in the app's strings. What else the reason asks of the person,
    /// such as how to reach them, isn't offered: the form asks only for details.
    ///
    /// ```swift
    /// let reasons = catalogue.reasons(for: .item).first.map(ReportForm.Reason.init)
    /// ```
    ///
    /// - Parameter reason: A reason from the operator's catalogue.
    public init(_ reason: ReportCatalogue.Reason) {
        self.init(id: reason.id.rawValue, title: Text(verbatim: reason.title), requiresDetails: reason.requiresDetails)
    }
}
