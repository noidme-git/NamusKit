import SwiftUI
import Testing
@testable import NamusKitUI

/// The fold read where the top bar sits in the safe area: folding a part takes its height off the scroll view's top
/// inset, and bringing it back adds it again, while the scroll view keeps where its content is; or, where the bar sits
/// above the scroll view, it gives the scroll view its height, and content held to its end moves with it. The fold
/// follows what people scroll, so its own change of the room never folds or brings the parts back, and a part folds
/// only once the content has gone past its height, so the content's top never shows under it folded.
extension TemplateChromeTests {
    /// The top inset with the folding parts shown, in points: the bars above the content.
    private static let shownInset: CGFloat = 100
    /// The folding parts' height, in points: a line where things are delivered, taller than the travel.
    private static let partHeight: CGFloat = 44

    /// A scroll view's geometry `offset` points from the top of 2,000 points of content under a top inset of
    /// ``shownInset``, read with the inset `inset`: the folding parts shown, or folded with ``partHeight`` taken off.
    private static func scroll(offset: CGFloat, inset: CGFloat = shownInset) -> TemplateScroll {
        TemplateScroll(ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: offset - shownInset),
            contentSize: CGSize(width: 390, height: 2_000),
            contentInsets: EdgeInsets(top: inset, leading: 0, bottom: 34, trailing: 0),
            containerSize: CGSize(width: 390, height: 844)
        ))
    }

    /// A fold that has followed `scrolls` in turn, its parts ``partHeight`` tall.
    private static func fold(following scrolls: [TemplateScroll]) -> TemplateChromeFold {
        var fold = TemplateChromeFold()
        for scroll in scrolls {
            fold.follow(scroll, travel: travel, foldingHeight: partHeight)
        }
        return fold
    }

    @Test(
        "Folded far down, the inset its fold frees leaves the parts folded",
        arguments: [300, 2_000 - 844] as [CGFloat]
    )
    func foldingKeepsItFolded(offset: CGFloat) {
        let folded = Self.fold(following: [Self.scroll(offset: 0), Self.scroll(offset: offset)])
        #expect(folded.isFolded)
        let after = Self.fold(following: [
            Self.scroll(offset: 0),
            Self.scroll(offset: offset),
            Self.scroll(offset: offset, inset: Self.shownInset - Self.partHeight)
        ])
        #expect(after.isFolded, "the same place, with the folded part's room given to the content")
    }

    @Test("Folded just past the part's height, the inset its fold frees leaves the parts folded")
    func foldingNearTheTopKeepsItFolded() {
        let after = Self.fold(following: [
            Self.scroll(offset: 0),
            Self.scroll(offset: 60),
            Self.scroll(offset: 60, inset: Self.shownInset - Self.partHeight)
        ])
        #expect(after.isFolded)
    }

    @Test("Scrolled the travel but not past the part's height, they stay: the content's top never shows under them")
    func shortOfThePartStays() {
        #expect(!Self.fold(following: [0, 10, 20, 30].map { Self.scroll(offset: $0) }).isFolded)
        #expect(Self.fold(following: [0, 10, 20, 30, 50].map { Self.scroll(offset: $0) }).isFolded)
    }

    @Test("Folded at the end of content held to it, the scroll view growing by the part's room leaves the parts folded")
    func heldToTheEndKeepsItFolded() {
        let content: CGFloat = 2_900
        let shown: CGFloat = 768
        let folded = shown + Self.partHeight
        let fold = Self.fold(following: [
            Self.scroll(position: 0, content: content, height: shown),
            Self.scroll(position: content - shown, content: content, height: shown),
            // The room the fold frees, given to the scroll view, which keeps the content's end where it was.
            Self.scroll(position: content - folded, content: content, height: folded)
        ])
        #expect(fold.isFolded)
        let back = Self.fold(following: [
            Self.scroll(position: 0, content: content, height: shown),
            Self.scroll(position: content - shown, content: content, height: shown),
            Self.scroll(position: content - folded, content: content, height: folded),
            Self.scroll(position: content - folded - Self.travel - 1, content: content, height: folded)
        ])
        #expect(!back.isFolded, "scrolling up the travel from where the room left it brings them back")
    }

    /// A scroll view `height` points tall, with no insets, holding `content` points of content at `position`.
    private static func scroll(position: CGFloat, content: CGFloat, height: CGFloat) -> TemplateScroll {
        TemplateScroll(ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: position),
            contentSize: CGSize(width: 390, height: content),
            contentInsets: EdgeInsets(),
            containerSize: CGSize(width: 390, height: height)
        ))
    }

    @Test("Folded, scrolling up to the content's top brings the parts back, and the inset they take back keeps them")
    func backAtTheTopStays() {
        let folded = Self.shownInset - Self.partHeight
        let scrolls = [
            Self.scroll(offset: 0),
            Self.scroll(offset: 300),
            Self.scroll(offset: 300, inset: folded),
            Self.scroll(offset: 100, inset: folded),
            // The top of the content, under the folded bar: 44 points above where it sits under the shown one.
            Self.scroll(offset: Self.partHeight, inset: folded)
        ]
        #expect(!Self.fold(following: scrolls).isFolded)
        let back = Self.fold(following: scrolls + [Self.scroll(offset: Self.partHeight)])
        #expect(!back.isFolded, "the same place, with the parts' room taken back")
    }
}
