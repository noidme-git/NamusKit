import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Cards in a tabbed screen's pane, laid out as the grid template lays its cards: in its columns, side by side on a
/// phone, one column at the largest text size, and one column outside a template.
@MainActor
struct TemplateGridTests {
    /// A pane of two cards, red then blue, in a template's grid.
    private static func pane(at textSize: DynamicTypeSize) -> some View {
        TabbedTemplate(selection: .constant("Items"), tabs: ["Items"]) { tab in
            Text(verbatim: tab)
        } pane: { _ in
            TemplateGrid {
                Color(ComponentDirection.red).frame(height: 120)
                Color(ComponentDirection.blue).frame(height: 120)
            }
        }
        .environment(\.dynamicTypeSize, textSize)
        .frame(width: 390, height: 844)
    }

    @Test("In a pane on a phone, two cards sit side by side, as the grid template's columns lay them")
    func sideBySide() throws {
        let arrangement = TemplateArrangement(width: 390, sizeClass: .compact, layout: .standard, stacksContent: false)
        #expect(arrangement.gridColumns == 2, "the grid template's own columns at this width")
        let pixels = try ComponentDirection.draw(Self.pane(at: .large), in: .solid, direction: .leftToRight)
        let red = Set(pixels.rows(showing: ComponentDirection.red))
        let blue = Set(pixels.rows(showing: ComponentDirection.blue))
        #expect(!red.isEmpty)
        #expect(!red.isDisjoint(with: blue), "in one row")
        let left = try #require(pixels.centreColumn(of: ComponentDirection.red))
        let right = try #require(pixels.centreColumn(of: ComponentDirection.blue))
        #expect(left < right)
    }

    @Test("At the largest text size the cards stack in one column, as the grid template's do")
    func stacked() throws {
        let pixels = try ComponentDirection.draw(Self.pane(at: .accessibility5), in: .solid, direction: .leftToRight)
        let red = Set(pixels.rows(showing: ComponentDirection.red))
        let blue = Set(pixels.rows(showing: ComponentDirection.blue))
        #expect(!red.isEmpty)
        #expect(!blue.isEmpty)
        #expect(red.isDisjoint(with: blue))
        let redEnd = try #require(red.max())
        let blueStart = try #require(blue.min())
        #expect(redEnd < blueStart, "red first, over blue")
    }

    @Test("Outside a template there are no template columns to take: one column")
    func outside() {
        #expect(TemplateGridLook.columns(nil).count == 1)
        let arrangement = TemplateArrangement(width: 390, sizeClass: .compact, layout: .standard, stacksContent: false)
        #expect(TemplateGridLook.columns(arrangement).count == 2)
    }
}
