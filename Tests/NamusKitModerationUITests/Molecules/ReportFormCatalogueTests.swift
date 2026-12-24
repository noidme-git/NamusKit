import NamusKitModeration
import NamusKitModerationUI
import NamusKitUI
import SwiftUI
import Testing

/// A reason from the operator's catalogue, as the kit's report form offers it: the identifier the desk checks, the
/// title as the operator words it in the person's language, and whether a report for it needs details.
struct ReportFormCatalogueTests {
    @Test(
        "A catalogue's reason keeps its identifier, its title as it is, and whether it needs details",
        arguments: [false, true]
    )
    func keepsWhatTheFormShows(requiresDetails: Bool) throws {
        let reason = ReportCatalogue.Reason(
            id: try #require(ReportCatalogue.Reason.ID(rawValue: "other")),
            title: "Something else",
            requiresDetails: requiresDetails,
            asks: [.contact, .links]
        )

        let offered = ReportForm.Reason(reason)

        #expect(offered == ReportForm.Reason(
            id: "other",
            title: Text(verbatim: "Something else"),
            requiresDetails: requiresDetails
        ))
    }

    @Test("A title is shown as the catalogue words it, never looked up as a key in the app's strings")
    func titleIsVerbatim() throws {
        let reason = ReportCatalogue.Reason(
            id: try #require(ReportCatalogue.Reason.ID(rawValue: "spam")),
            title: "Spam"
        )

        #expect(ReportForm.Reason(reason).title != Text("Spam"))
    }
}
