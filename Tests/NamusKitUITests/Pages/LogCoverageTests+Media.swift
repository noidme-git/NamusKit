import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    // MARK: - Driving the paging, quotes, link previews and thumbnails, as ``drive(_:into:)`` asks

    /// A page the carousel's drive shows.
    private struct DrivenPage: Identifiable {
        let id: String
    }

    /// Draws a ``Carousel``, then settles it as a person's swipe and the app's change of page do, through the seam its
    /// scroll calls once it comes to rest. Its indicator writes its own taps.
    static func driveCarousel(_ log: Log) -> [Written] {
        let pages = [DrivenPage(id: appText), DrivenPage(id: "b")]
        _ = Stage(Carousel(appText, pages, selection: .constant(0)) { Text(verbatim: $0.id) }.log(log))
        let selection = HeldValue(0)
        let events = CarouselEvents(log: log)
        CarouselLook.settle(on: 1, from: 0, byPerson: true, selection: selection.binding, events: events)
        CarouselLook.settle(on: 0, from: 1, byPerson: false, selection: selection.binding, events: events)
        return [
            Written(.debug, "settled page=1"),
            Written(.info, "swiped page=1"),
            Written(.debug, "settled page=0")
        ]
    }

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

    /// Draws a ``MediaThumbnail`` of a video, then opens it, and a view-once photo, through the seam its button calls.
    /// Its image and its overlay write their own loads and taps.
    static func driveMediaThumbnail(_ log: Log) -> [Written] {
        let video = MediaThumbnail.Kind.video(length: .seconds(5))
        _ = Stage(MediaThumbnail(ImageReference(id: appText), kind: video) {}.log(log))
        let events = MediaThumbnailEvents(log: log)
        MediaThumbnailLook.open(kind: video, viewOnce: nil, events: events) {}
        MediaThumbnailLook.open(kind: .photo, viewOnce: .unopened, events: events) {}
        return [Written(.info, "opened kind=video"), Written(.info, "opened kind=photo viewOnce=true")]
    }
}
