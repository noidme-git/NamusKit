import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    // MARK: - Driving the paging, quotes, link previews and thumbnails, as ``drive(_:into:)`` asks

    /// Draws a ``QuoteBlock`` of the app's words, then taps it through the seam its button calls.
    static func driveQuoteBlock(_ log: Log) -> [Written] {
        let quote = QuoteSummary(
            author: Text(verbatim: appText),
            colorSeed: appText,
            content: .available(kind: .text, excerpt: Text(verbatim: appText))
        )
        _ = Stage(QuoteBlock(quote) {}.log(log))
        QuoteBlockLook.tap(events: QuoteBlockEvents(log: log)) {}
        return [Written(.info, "tapped")]
    }
}
