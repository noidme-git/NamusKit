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

    /// Draws a compact ``LinkCard`` titled with the app's words, then opens it and removes it through the seams its
    /// buttons call.
    static func driveLinkCard(_ log: Log) -> [Written] {
        guard let url = URL(string: "https://example.com/page"), let destination = LinkDestination(url: url) else {
            return []
        }
        let words = Text(verbatim: appText)
        let link = LinkSummary(destination: destination, title: words, detail: words)
        _ = Stage(LinkCard(link, style: .compact) {}.log(log))
        let events = LinkCardEvents(log: log)
        LinkCardLook.open(link, with: OpenURLAction { _ in .handled }, events: events)
        LinkCardLook.remove(events: events) {}
        return [Written(.info, "tapped"), Written(.info, "removed")]
    }
}
