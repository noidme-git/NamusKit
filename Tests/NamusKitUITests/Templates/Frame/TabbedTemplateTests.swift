import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The tabbed template: a row of tabs pinned under the app's header that switches the panes under it, each kept where
/// it was scrolled; the chosen pane read as a group by its tab's title, which VoiceOver moves to; what it writes; and
/// its layout in both directions and at the largest text size.
@MainActor
struct TabbedTemplateTests {
    /// A store's sections, as an app would pass them.
    private enum Section: String, CaseIterable, Hashable {
        case items, categories, reviews
    }

    @Test("Each pane keeps where it was scrolled: switching away and back returns to it")
    func panesKeepTheirPlace() {
        var offsets = TemplatePaneOffsets<Section>()
        offsets.current = 300
        #expect(offsets.switching(from: .items, to: .reviews) == 0, "a pane never opened starts at its top")
        offsets.current = 120
        #expect(offsets.switching(from: .reviews, to: .items) == 300)
        #expect(offsets.switching(from: .items, to: .reviews) == 120)
    }

    @Test("A pane switched to and back without scrolling keeps the place it had")
    func unscrolledKeepsItsPlace() {
        var offsets = TemplatePaneOffsets<Section>()
        offsets.current = 80
        _ = offsets.switching(from: .items, to: .categories)
        _ = offsets.switching(from: .categories, to: .reviews)
        #expect(offsets.switching(from: .reviews, to: .items) == 80)
        #expect(offsets.switching(from: .items, to: .categories) == 0)
    }

    @Test("Only the chosen tab's pane is drawn")
    func drawsTheChosenPane() throws {
        func tabbed(_ chosen: Section) throws -> Pixels {
            try ComponentDirection.draw(
                Self.tabbed(chosen).frame(width: 390, height: 844),
                in: .solid,
                direction: .leftToRight
            )
        }
        let items = try tabbed(.items)
        let reviews = try tabbed(.reviews)
        #expect(!items.rows(showing: ComponentDirection.red).isEmpty)
        #expect(items.rows(showing: ComponentDirection.blue).isEmpty)
        #expect(!reviews.rows(showing: ComponentDirection.blue).isEmpty)
        #expect(reviews.rows(showing: ComponentDirection.red).isEmpty)
    }

    @Test("The chosen pane is read as a group named by its tab's title, and the tabs as the tab strip reads them")
    func readings() {
        let applied = AppliedAccessibilityReading.values(in: Self.tabbed(.reviews).frame(width: 390, height: 844))
        #expect(applied.contains(TabbedTemplateLook.pane(titled: Text(verbatim: "Reviews"))))
        #expect(applied.contains(TabStripLook.accessibility))
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(TabbedTemplateLook.pane(titled: Text(verbatim: "Reviews")).element == .container)
    }

    @Test("Drawn under a log, it writes that it appeared under its own category, never a tab's title or a pane's words")
    func drawnLog() {
        let log = ComponentLog()
        _ = ImageRenderer(content: Self.tabbed(.items).frame(width: 390, height: 844).log(log.log)).cgImage
        let written = log.sink.entries.filter { $0.category == TabbedTemplateEvents.category }
        #expect(
            written.map(LogCoverageTests.Written.init) == [LogCoverageTests.Written(.notice, "appeared phase=loaded")]
        )
        #expect(!log.sink.entries.contains { $0.message.contains("Reviews") || $0.message.contains("Items") })
    }

    @Test(
        "A pane leads from the leading edge: on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func paneLeads(direction: LayoutDirection) throws {
        let tabbed = TabbedTemplate(selection: .constant(Section.items), tabs: Section.allCases) { section in
            Text(verbatim: section.rawValue.capitalized)
        } pane: { _ in
            // Room first, so the probes sit below the pinned tabs as the screen is drawn off screen.
            Color.clear
                .frame(height: 200)
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        }
        .frame(width: 390, height: 844)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: tabbed,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size the header scrolls with the pane rather than take the screen, and all of it draws")
    func largestText() throws {
        let tabbed = TabbedTemplate(selection: .constant(Section.items), tabs: Section.allCases) { section in
            Text(verbatim: section.rawValue.capitalized)
        } pane: { _ in
            Text(verbatim: "Linen shirt, cotton, in six colours, made to order and delivered in a week")
        } header: {
            Text(verbatim: "A handloom store in Pune, open every day but Monday")
        }
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(tabbed, width: 390, height: 844, family: .solid, direction: .leftToRight)
    }

    /// A tabbed screen with `chosen` chosen: the items pane red, the categories pane green, and the reviews pane blue.
    private static func tabbed(_ chosen: Section) -> some View {
        TabbedTemplate(selection: .constant(chosen), tabs: Section.allCases) { section in
            Text(verbatim: section.rawValue.capitalized)
        } pane: { section in
            switch section {
            case .items: Color(ComponentDirection.red).frame(height: 400)
            case .categories: Color.green.frame(height: 400)
            case .reviews: Color(ComponentDirection.blue).frame(height: 400)
            }
        } header: {
            Text(verbatim: "A handloom store")
        }
    }
}
