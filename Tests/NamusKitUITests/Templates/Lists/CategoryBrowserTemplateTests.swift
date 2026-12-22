import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The category browser: the app's search pinned above a rail of its categories beside the chosen one's pane, the
/// chosen one the app's own, the pane's phases drawn in the pane, the offline bar, what VoiceOver reads first, and
/// what it writes, in both directions and at the largest text size.
@MainActor
struct CategoryBrowserTemplateTests {
    typealias Written = LogCoverageTests.Written

    /// Four of an app's categories.
    static let categories = RailSplitTests.aisles(4)

    /// A browser of the four categories, `chosen` chosen: its search the blue probe, each pane the red one.
    static func browser(
        chosen: String = "aisle-0",
        phase: ContentPhase = .loaded,
        failure: Text? = nil,
        onRetry: (@MainActor () -> Void)? = nil
    ) -> some View {
        CategoryBrowserTemplate(
            items: categories,
            selection: .constant(chosen),
            phase: phase,
            failure: failure,
            onRetry: onRetry
        ) { category in
            Text(verbatim: category.id)
        } pane: { _ in
            ComponentDirection.probe(ComponentDirection.red)
        } search: {
            ComponentDirection.probe(ComponentDirection.blue)
        }
        .frame(width: 390, height: 640)
    }

    @Test("The rail reads before the pane, each category with its place, the app's chosen one selected")
    func railAndPane() {
        let applied = AppliedAccessibilityReading.values(in: Self.browser(chosen: "aisle-2"))
        #expect(applied.contains(RailSplitLook.railAccessibility))
        #expect(applied.contains(RailSplitLook.paneAccessibility))
        #expect(applied.contains(RailSplitLook.entryAccessibility(index: 2, count: 4, isChosen: true)))
        #expect(applied.contains(RailSplitLook.entryAccessibility(index: 0, count: 4, isChosen: false)))
        // The screen reads as a container of its parts, as every template's.
        #expect(applied.contains(TemplateFrameLook.frame))
    }

    @Test("The app's search is pinned above the rail and the pane", arguments: ComponentDirection.directions)
    func searchAbove(direction: LayoutDirection) throws {
        let pixels = try ComponentDirection.draw(Self.browser(), in: .solid, direction: direction)
        let search = pixels.rows(showing: ComponentDirection.blue)
        let pane = pixels.rows(showing: ComponentDirection.red)
        let searchBottom = try #require(search.last)
        let paneTop = try #require(pane.first)
        #expect(searchBottom < paneTop)
    }

    @Test("The pane follows the rail in the reading order: at the trailing side, so on the left right to left")
    func paneAfterRail() throws {
        // A pane drawn red across its whole width, so its middle is the pane's.
        let browser = CategoryBrowserTemplate(items: Self.categories, selection: .constant("aisle-0")) { category in
            Text(verbatim: category.id)
        } pane: { _ in
            Color(ComponentDirection.red)
                .frame(maxWidth: .infinity, minHeight: 40)
        }
        .frame(width: 390, height: 640)
        let leftToRight = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: browser,
            family: .solid,
            direction: .leftToRight
        )
        let rightToLeft = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: browser,
            family: .solid,
            direction: .rightToLeft
        )
        #expect(try #require(leftToRight) > 0.5)
        #expect(try #require(rightToLeft) < 0.5)
    }

    @Test("While the chosen pane loads, placeholders stand in it and the rail stays")
    func paneLoading() {
        let applied = AppliedAccessibilityReading.values(in: Self.browser(phase: .loading))
        #expect(applied.contains(RailSplitLook.railAccessibility))
        #expect(applied.contains(SkeletonAccessibility(isLoading: true).loading ?? .hidden))
    }

    /// The test checked the log and the pane, so a browser that never drew the offline bar passed it.
    @Test("Offline, the frame's offline bar sits over the screen and the pane keeps what the app last had")
    func offline() throws {
        let log = ComponentLog()
        _ = Stage(Self.browser(phase: .offline(lastUpdated: nil)).log(log.log))
        let written = log.sink.entries.filter { $0.category == CategoryBrowserTemplateEvents.category }
        #expect(written.map(Written.init) == [Written(.notice, "appeared phase=offline")])
        // The bar every template shows offline: a banner in the warning tone, with no date given, that says itself
        // once and goes with the screen.
        let banners = log.sink.entries.filter { $0.category == BannerEvents.category }.map(\.message)
        #expect(banners == [
            "appeared tone=warning message=false actions=false closable=false announces=whenFirstShown",
            "announced spoken=true",
            "disappeared"
        ])
        // Its words read as one element, which the loaded browser doesn't draw.
        let bars = { (values: [ViewAccessibility]) in values.count { $0 == Banner<EmptyView>.wordsAccessibility } }
        let offline = AppliedAccessibilityReading.values(in: Self.browser(phase: .offline(lastUpdated: nil)))
        #expect(bars(offline) == bars(AppliedAccessibilityReading.values(in: Self.browser())) + 1)
        let pixels = try ComponentDirection.draw(
            Self.browser(phase: .offline(lastUpdated: nil)),
            in: .solid,
            direction: .leftToRight
        )
        #expect(!pixels.rows(showing: ComponentDirection.red).isEmpty, "the pane still shows")
    }

    @Test("It writes as it shows and goes, and a failed pane only as the rail split writes it, never the app's words")
    func writes() {
        let log = ComponentLog()
        func browser(isShown: Bool, phase: ContentPhase) -> some View {
            Shown(isShown: isShown) {
                CategoryBrowserTemplate(
                    items: Self.categories,
                    selection: .constant("aisle-1"),
                    phase: phase,
                    failure: Text(verbatim: LogCoverageTests.appText)
                ) { _ in
                    Text(verbatim: LogCoverageTests.appText)
                } pane: { _ in
                    Text(verbatim: LogCoverageTests.appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log.log)
        }
        let stage = Stage(browser(isShown: true, phase: .loaded))
        stage.show(browser(isShown: true, phase: .failed))
        stage.show(browser(isShown: false, phase: .failed))
        let own = log.sink.entries.filter { $0.category == CategoryBrowserTemplateEvents.category }
        #expect(own.map(Written.init) == [
            Written(.notice, "appeared phase=loaded"),
            Written(.notice, "disappeared")
        ])
        let rail = log.sink.entries.filter { $0.category == RailSplitEvents.category }
        #expect(rail.map(Written.init) == [Written(.warning, "paneFailed index=1")])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("A failed pane's Try Again runs the app's own main-actor action, as every template's actions are")
    func retry() throws {
        let pane = PaneModel()
        let drawn = DrawnAccessibility(
            Self.browser(phase: .failed, failure: Text(verbatim: "Couldn't load"), onRetry: pane.reload)
        )
        try drawn.activate { $0 == ContentLineLook.retryAccessibility }
        #expect(pane.reloads == 1)
    }

    /// The test checked what the rail and the chips both apply, so a browser that kept its rail at the largest sizes
    /// passed it.
    @Test(
        "At the largest text size the rail gives way to chips over the pane, and the search still leads",
        arguments: ComponentDirection.directions
    )
    func largestText(direction: LayoutDirection) throws {
        // The categories red and the pane blue: the pane beside them at the default size, under them at the largest.
        func browser(_ size: DynamicTypeSize) -> some View {
            CategoryBrowserTemplate(items: Self.categories, selection: .constant("aisle-0")) { _ in
                ComponentDirection.probe(ComponentDirection.red)
            } pane: { _ in
                ComponentDirection.probe(ComponentDirection.blue)
            }
            .frame(width: 390, height: 640)
            .environment(\.dynamicTypeSize, size)
        }
        func placement(_ size: DynamicTypeSize) throws -> PartPlacement {
            try PartPlacement.of(
                ComponentDirection.blue,
                against: ComponentDirection.red,
                in: ComponentDirection.draw(browser(size), in: .solid, direction: direction),
                direction: direction,
                tolerance: PartPlacement.textTolerance
            )
        }
        #expect(try placement(.large) == .after, "\(direction)")
        let stacked = try placement(.accessibility5)
        guard case .below = stacked else {
            Issue.record("the pane isn't under the chips: \(stacked), \(direction)")
            return
        }
        // The chips read as a tab strip's tabs, by the app's words, with their places, the app's chosen one selected.
        let largest = Self.browser().environment(\.dynamicTypeSize, .accessibility5)
        let applied = AppliedAccessibilityReading.values(in: largest)
        let chosen = TabStripLook.tabAccessibility(title: nil, count: nil, index: 0, of: 4, isChosen: true)
        #expect(applied.contains(chosen))
        let pixels = try ComponentDirection.draw(largest, in: .solid, direction: direction)
        let searchBottom = try #require(pixels.rows(showing: ComponentDirection.blue).last)
        let paneTop = try #require(pixels.rows(showing: ComponentDirection.red).first)
        #expect(searchBottom < paneTop)
    }
}

/// An app's model of the chosen category's pane, on the main actor, as an app's models are.
@MainActor
private final class PaneModel {
    /// How many times it was asked to load again.
    private(set) var reloads = 0

    /// Loads the pane again.
    func reload() {
        reloads += 1
    }
}
