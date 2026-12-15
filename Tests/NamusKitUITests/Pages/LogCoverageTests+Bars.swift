import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``QuoteBar`` for an edit, then closes it through the seam its button calls, and returns what it writes.
    static func driveQuoteBar(_ log: Log) -> [Written] {
        let quote = QuoteSummary(
            author: Text(verbatim: appText),
            colorSeed: appText,
            content: .available(kind: .text, excerpt: Text(verbatim: appText))
        )
        _ = Stage(QuoteBar(quote, kind: .edit) {}.log(log))
        QuoteBarLook.close(.edit, events: QuoteBarEvents(log: log)) {}
        return [Written(.info, "closed kind=edit")]
    }

}
