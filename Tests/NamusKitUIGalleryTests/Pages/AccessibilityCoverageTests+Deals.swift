import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the deal and auction samples.
    static func dealReading(of sample: ProgressSample) -> Reading {
        switch sample {
        case .dealCardUpcoming:
            // The time to the start is named by the app's words for the wait.
            .element(DealCardLook.startAccessibility(Text(verbatim: "Starts in")))
        case .bidPanel:
            // Where it stands, its parts one by one, before Place bid; then the chips and the field.
            .element(BidPanelLook.chooserAccessibility)
        case .bidPanelWon:
            // Ended: where it stands alone, its parts one by one.
            .element(BidPanelLook.summaryAccessibility)
        case .bidHistory:
            // A group of rows, each bid one element: who bid, then the amount and when.
            .element(BidHistoryListLook.accessibility)
        default:
            // One button, read by its words in the order drawn: its photo left out, its countdown "Time left".
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        }
    }
}
