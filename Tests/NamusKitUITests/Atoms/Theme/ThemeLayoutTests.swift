import SwiftUI
import Testing
@testable import NamusKitUI

/// The theme's layout: the margins, gutters, columns, readable width and side column a screen takes at each width
/// class, which every template lays itself out with, so a theme decides them as it decides spacing.
struct ThemeLayoutTests {
    @Test("The standard layout: 16-point margins and 12-point gutters compact, 24 and 16 regular, from 600 points")
    func standard() {
        let layout = Theme.Layout.standard
        #expect(layout.compact == Theme.LayoutMetrics(
            margin: 16,
            gutter: 12,
            minimumColumnWidth: 144,
            readableWidth: 672
        ))
        #expect(layout.regular == Theme.LayoutMetrics(
            margin: 24,
            gutter: 16,
            minimumColumnWidth: 180,
            readableWidth: 672
        ))
        #expect(layout.sideColumnWidth == 320)
        #expect(layout.regularMinimumWidth == 600)
        #expect(layout.panelShare == 0.5)
        #expect(layout.stackedPanelShare == 0.75)
        #expect(layout[.compact] == layout.compact)
        #expect(layout[.regular] == layout.regular)
    }

    @Test(
        "The width class follows the width a screen is given, and a compact size class wherever the system gives one",
        arguments: [
            WidthCase(width: 390, sizeClass: nil, expected: .compact),
            WidthCase(width: 599.5, sizeClass: nil, expected: .compact),
            WidthCase(width: 600, sizeClass: nil, expected: .regular),
            WidthCase(width: 820, sizeClass: nil, expected: .regular),
            // A phone held sideways: wide, but the system says compact.
            WidthCase(width: 852, sizeClass: .compact, expected: .compact),
            // A narrow column of a wide screen: the size class says regular, the width says compact.
            WidthCase(width: 500, sizeClass: .regular, expected: .compact),
            WidthCase(width: 1_024, sizeClass: .regular, expected: .regular)
        ]
    )
    func widthClass(of screen: WidthCase) {
        let widthClass = Theme.Layout.standard.widthClass(forWidth: screen.width, sizeClass: screen.sizeClass)
        #expect(widthClass == screen.expected)
    }

    @Test(
        "A grid takes as many columns as fit at their narrowest between the margins, and always at least one",
        arguments: [
            // 390 points: 358 between 16-point margins fit two 144-point columns and a 12-point gutter, not three.
            ColumnsCase(width: 390, widthClass: .compact, expected: 2),
            ColumnsCase(width: 375, widthClass: .compact, expected: 2),
            ColumnsCase(width: 320, widthClass: .compact, expected: 1),
            ColumnsCase(width: 820, widthClass: .regular, expected: 4),
            ColumnsCase(width: 1_180, widthClass: .regular, expected: 5),
            ColumnsCase(width: 0, widthClass: .compact, expected: 1),
            ColumnsCase(width: -40, widthClass: .regular, expected: 1)
        ]
    )
    func columns(of grid: ColumnsCase) {
        #expect(Theme.Layout.standard.columns(fitting: grid.width, in: grid.widthClass) == grid.expected)
    }

    @Test("Density scales the margins and gutters on the 2-point grid, and leaves the widths as they are")
    func byDensity() {
        let compact = Theme.Layout.standard.scaled(for: .compact)
        #expect([compact.compact.margin, compact.compact.gutter, compact.regular.margin, compact.regular.gutter]
            == [12, 10, 18, 12])
        let comfortable = Theme.Layout.standard.scaled(for: .comfortable)
        #expect([
            comfortable.compact.margin, comfortable.compact.gutter, comfortable.regular.margin,
            comfortable.regular.gutter
        ] == [20, 16, 30, 20])
        #expect(Theme.Layout.standard.scaled(for: .regular) == .standard)
        for density in Theme.Density.allCases {
            let scaled = Theme.Layout.standard.scaled(for: density)
            #expect(scaled.compact.minimumColumnWidth == 144, "\(density)")
            #expect(scaled.regular.readableWidth == 672, "\(density)")
            #expect(scaled.sideColumnWidth == 320, "\(density)")
            #expect(scaled.regularMinimumWidth == 600, "\(density)")
        }
    }

    @Test("The resolved theme lays out at its density, a compact one loosened at accessibility text sizes")
    func resolved() {
        let compact = Theme(density: .compact)
        let resolved = ResolvedTheme(theme: compact, settings: .standard)
        #expect(resolved.layout == Theme.Layout.standard.scaled(for: .compact))
        let large = ResolvedTheme(theme: compact, settings: AccessibilityPreferences(dynamicTypeSize: .accessibility3))
        #expect(large.layout == .standard)
    }

    @Test("Every built-in family lays out with the standard layout, so no screen moves between them")
    func families() {
        for family in Theme.Family.allCases {
            #expect(family.theme.layout == .standard, "\(family)")
        }
        #expect(Theme().layout == .standard)
    }

    @Test("A theme's own layout makes it a different theme, and reaches the views")
    func ownLayout() {
        var layout = Theme.Layout.standard
        layout.sideColumnWidth = 280
        layout.compact.margin = 20
        let theme = Theme(layout: layout)
        #expect(theme != .glass)
        #expect(theme == Theme(layout: layout))
        #expect(ResolvedTheme(theme: theme, settings: .standard).layout.compact.margin == 20)
        var changed = Theme.glass
        changed.layout = layout
        #expect(changed == theme)
    }

    @Test("A panel takes its share, a larger one at accessibility text sizes, kept from 0 to 1 whatever the theme says")
    func panelShares() {
        #expect(Theme.Layout.standard.panelShare(stacksContent: false) == 0.5)
        #expect(Theme.Layout.standard.panelShare(stacksContent: true) == 0.75)
        var layout = Theme.Layout.standard
        layout.panelShare = -0.2
        layout.stackedPanelShare = 1.5
        #expect(layout.panelShare(stacksContent: false) == 0)
        #expect(layout.panelShare(stacksContent: true) == 1)
        layout.panelShare = .nan
        #expect(layout.panelShare(stacksContent: false) == 1)
    }

    @Test("A negative margin or gutter is drawn as none, and a grid still takes one column")
    func negativeMeasures() {
        var layout = Theme.Layout.standard
        layout.compact.margin = -8
        layout.compact.gutter = -4
        layout.compact.minimumColumnWidth = -100
        let scaled = layout.scaled(for: .regular)
        #expect(scaled.compact.margin == 0)
        #expect(scaled.compact.gutter == 0)
        #expect(layout.columns(fitting: 390, in: .compact) >= 1)
    }

    @Test("Verify finds a side column that squeezes the main column at the narrowest regular width, and no other")
    func verifiesTheSideColumn() {
        for family in Theme.Family.allCases {
            #expect(!family.theme.verify().contains(.sideColumnTooWide), "\(family)")
        }
        var layout = Theme.Layout.standard
        // 600 points less 24-point margins and a 16-point gutter leave 536: a 360-point column squeezes the main one
        // to 176, under its narrowest, 180; a 356-point one leaves it exactly 180.
        layout.sideColumnWidth = 360
        #expect(Theme(layout: layout).verify().contains(.sideColumnTooWide))
        layout.sideColumnWidth = 356
        #expect(!Theme(layout: layout).verify().contains(.sideColumnTooWide))
        // At the comfortable density the margins and gutter grow, so the same column no longer fits.
        #expect(Theme(density: .comfortable, layout: layout).verify().contains(.sideColumnTooWide))
        #expect(Theme.Problem.sideColumnTooWide.description.contains("side column"))
    }
}

extension ThemeLayoutTests {
    /// A screen's width and the system's size class there, and the width class it must take.
    struct WidthCase: Sendable {
        let width: CGFloat
        let sizeClass: UserInterfaceSizeClass?
        let expected: Theme.WidthClass
    }

    /// A grid's width and width class, and how many columns it must take.
    struct ColumnsCase: Sendable {
        let width: CGFloat
        let widthClass: Theme.WidthClass
        let expected: Int
    }
}
