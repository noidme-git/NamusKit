#if os(macOS)
import AppKit
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The grid in a window, where its scroll views are the system's: the grid's margins are its own scroll view's insets
/// and reach no scroll view nested in its content, so a full-width row that scrolls sideways, such as a shelf, starts
/// at the grid's margin, as the cards do, and adds none of its own.
extension GridTemplateTests {
    @Test("A full-width row that scrolls sideways starts at the grid's margin, as the cards do, adding none of its own")
    func sidewaysRowKeepsToTheMargin() throws {
        let grid = GridTemplate {
            TemplateDrawing.bar(ComponentDirection.blue, height: 40)
            ScrollView(.horizontal) {
                Color(ComponentDirection.red)
                    .frame(width: 1_000, height: 40)
            }
            .gridFullWidth()
        }
        .frame(width: 390, height: 640)
        .theme(.solid)
        let host = NSHostingView(rootView: grid)
        let window = WindowedView(host: host, size: CGSize(width: 390, height: 640))
        defer { window.close() }
        let layout = ResolvedTheme(theme: Theme.Family.solid.theme, settings: .standard).layout
        let margin = TemplateArrangement(width: 390, sizeClass: nil, layout: layout, stacksContent: false).margin
        let scrollViews = host.scrollViews
        try #require(scrollViews.count == 2, "the grid's and the row's")
        let (own, row) = (scrollViews[0], scrollViews[1])
        #expect(own.contentInsets.left == margin && own.contentInsets.right == margin, "the grid's margins")
        #expect(row.contentInsets.left == 0 && row.contentInsets.right == 0, "none of the row's own")
        #expect(row.contentView.bounds.minX == 0, "the row's first item at its leading edge")
        #expect(row.convert(row.bounds, to: nil).minX == margin, "the row at the grid's margin, where the card starts")
    }
}
#endif
