import SwiftUI
import Testing
@testable import NamusKitUI

/// The arrangement each width and text size gives a template: its width class, margins and gutter, whether a side
/// column fits, where the main column's content sits, and whether its own bar pins.
@MainActor
struct TemplateArrangementTests {
    @Test("A phone held upright lays out one column at the compact margins, and a grid of two")
    func compact() {
        let arrangement = Self.arrangement(width: 390, sizeClass: .compact)
        #expect(arrangement.widthClass == .compact)
        #expect(arrangement.margin == 16)
        #expect(arrangement.gutter == 12)
        #expect(!arrangement.fitsSideColumn)
        #expect(arrangement.pinsTopBar)
        #expect(arrangement.gridColumns == 2)
        #expect(arrangement.readableInset(in: 390) == 16)
        #expect(arrangement.mainColumn(besideSideColumnAt: nil) == TemplateMainColumn(
            isBesideSideColumn: false,
            leadingInset: 16,
            trailingInset: 16
        ))
    }

    @Test("A wide screen puts the side column beside the main one, whose words keep the readable width in the middle")
    func regular() {
        let arrangement = Self.arrangement(width: 1_180, sizeClass: .regular)
        #expect(arrangement.widthClass == .regular)
        #expect(arrangement.margin == 24)
        #expect(arrangement.fitsSideColumn)
        #expect(arrangement.sideColumnWidth == 320)
        #expect(arrangement.gridColumns == 5)
        // Beside a trailing side column: 1,180 less two 24-point margins, the 16-point gutter and the 320-point column
        // leaves 796 for the words, which keep the 672-point readable width, 62 more at each side.
        #expect(arrangement.mainColumn(besideSideColumnAt: .trailing) == TemplateMainColumn(
            isBesideSideColumn: true,
            leadingInset: 86,
            trailingInset: 78
        ))
        #expect(arrangement.mainColumn(besideSideColumnAt: .leading) == TemplateMainColumn(
            isBesideSideColumn: true,
            leadingInset: 78,
            trailingInset: 86
        ))
        // Alone, the words keep the readable width in the middle of the whole width.
        #expect(arrangement.mainColumn(besideSideColumnAt: nil) == TemplateMainColumn(
            isBesideSideColumn: false,
            leadingInset: 254,
            trailingInset: 254
        ))
    }

    @Test("Beside a side column the main column has the theme's own width: the margin outside, the gutter between")
    func marginAndGutter() {
        var layout = Theme.Layout.standard
        layout.regular.margin = 40
        layout.regular.gutter = 8
        layout.regular.minimumColumnWidth = 180
        layout.sideColumnWidth = 320
        let arrangement = Self.arrangement(width: 600, sizeClass: nil, layout: layout)
        #expect(arrangement.fitsSideColumn)
        // 600 - 2 × 40 - 8 - 320 leaves the 192 points the theme's check measures; the main column's view runs
        // from the screen's edge to the side column, 240 points, its words 40 in from the edge and 8 from the side.
        #expect(layout.mainColumnWidth(besideSideColumnIn: 600) == 192)
        let column = arrangement.mainColumn(besideSideColumnAt: .trailing)
        #expect(column == TemplateMainColumn(isBesideSideColumn: true, leadingInset: 40, trailingInset: 8))
        #expect(600 - arrangement.sideColumnWidth - arrangement.margin - column.leadingInset - column.trailingInset
            == 192)
    }

    @Test("At accessibility text sizes everything lays out in one column, a grid's too, at any width")
    func stacked() {
        let arrangement = Self.arrangement(width: 1_180, sizeClass: .regular, stacksContent: true)
        #expect(!arrangement.fitsSideColumn)
        #expect(!arrangement.pinsTopBar)
        #expect(arrangement.gridColumns == 1)
    }

    @Test("A side column shows only where the main column keeps its least width, never where the system says compact")
    func sideColumnRoom() {
        var layout = Theme.Layout.standard
        layout.sideColumnWidth = 420
        // 700 - 48 - 16 - 420 = 216 fits a 180-point column; 640 leaves 156, which doesn't.
        #expect(Self.arrangement(width: 700, sizeClass: nil, layout: layout).fitsSideColumn)
        #expect(!Self.arrangement(width: 640, sizeClass: nil, layout: layout).fitsSideColumn)
        #expect(!Self.arrangement(width: 852, sizeClass: .compact).fitsSideColumn)
    }

    /// The arrangement at `width` with the standard layout, unless given another.
    private static func arrangement(
        width: CGFloat,
        sizeClass: UserInterfaceSizeClass?,
        layout: Theme.Layout = .standard,
        stacksContent: Bool = false
    ) -> TemplateArrangement {
        TemplateArrangement(width: width, sizeClass: sizeClass, layout: layout, stacksContent: stacksContent)
    }
}
