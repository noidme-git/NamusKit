import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitModerationUI
import NamusKitUI
import SwiftUI
import Testing

/// The names 0.1.0 had for the reasons a listing is reported for, kept for one minor as deprecated forwarders onto the
/// kit's report catalogue: the words' report reasons, and the words made with them.
struct DeprecatedNamesTests {
    @available(*, deprecated, message: "Tests the report reasons the listings' words had")
    @Test("The words' report reasons are the report catalogue's reasons for items, as the report form offers them")
    func reportReasonsForward() {
        let reasons = ListingWords.standard.reportReasons

        #expect(reasons == ListingWords.reportCatalogue().reasons.map(ReportForm.Reason.init))
        #expect(reasons.map(\.id) == ["scam", "prohibited", "offensive", "wrong-category", "unavailable", "other"])
    }

    @available(*, deprecated, message: "Tests the report reasons the listings' words had")
    @Test("Words made with report reasons keep them, an app's replace them, and the other groups stay standard")
    func reportReasonsReplaced() {
        var words = ListingWords(reportReasons: [ReportForm.Reason(id: "spam", title: Text(verbatim: "Spam"))])
        let kept = words.reportReasons.map(\.id)
        words.reportReasons = [ReportForm.Reason(id: "fraud", title: Text(verbatim: "Fraud"))]

        #expect(kept == ["spam"])
        #expect(words.reportReasons.map(\.id) == ["fraud"])
        #expect(ListingWordsTests.english(words.state(.live, nil)) == "Active")
    }
}
