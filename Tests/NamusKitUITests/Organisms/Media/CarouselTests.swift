import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CarouselTests {
    /// A page of the samples: an identifier that outlives its place among the pages.
    struct Page: Identifiable, Hashable {
        let id: String
    }

    static let pages = ["front", "side", "back"].map(Page.init)

    static func carousel(selection: Int) -> some View {
        Carousel(String("Photos"), pages, selection: .constant(selection)) { page in
            Text(verbatim: page.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @Test("A scroll that comes to rest on another page selects it: written at debug, and at info when a person swiped")
    func settling() {
        let log = ComponentLog()
        let events = CarouselEvents(log: log.log)
        let selection = HeldValue(0)
        CarouselLook.settle(on: 1, from: 0, byPerson: true, selection: selection.binding, events: events)
        #expect(selection.value == 1)
        // The app or the indicator moved it: the scroll settles there, and only the page is written.
        CarouselLook.settle(on: 2, from: 1, byPerson: false, selection: selection.binding, events: events)
        #expect(selection.value == 2)
        // A swipe that springs back to the page it left writes nothing.
        CarouselLook.settle(on: 2, from: 2, byPerson: true, selection: selection.binding, events: events)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "settled page=1"),
            LogCoverageTests.Written(.info, "swiped page=1"),
            LogCoverageTests.Written(.debug, "settled page=2")
        ])
    }

    @Test("The page at rest is the one the scroll position names; a selection outside the pages shows the nearest end")
    func pages() {
        let ids = Self.pages.map(\.id)
        #expect(CarouselLook.page(atRest: "side", in: ids) == 1)
        #expect(CarouselLook.page(atRest: "gone", in: ids) == nil)
        #expect(CarouselLook.page(atRest: nil, in: ids) == nil)
        #expect(CarouselLook.shown(7, count: 3) == 2)
        #expect(CarouselLook.shown(-1, count: 3) == 0)
        #expect(CarouselLook.shown(1, count: 0) == 0)
    }

    @Test("VoiceOver reads the pages as a group named by the title, the current page alone, then the indicator")
    func words() {
        let group = CarouselLook.accessibility(title: Text(verbatim: "Photos"))
        #expect(group.element == .container)
        #expect(AccessibilityWords(group).label == "Photos")
        #expect(CarouselLook.pageAccessibility(isCurrent: false).isHidden)
        #expect(!CarouselLook.pageAccessibility(isCurrent: true).isHidden)
        // The pages are in a lazy stack, which a drawing offscreen doesn't build: the group and the indicator are read
        // as drawn, and each page's reading by its value above.
        let applied = AppliedAccessibilityReading.values(in: Self.carousel(selection: 1).frame(width: 240, height: 160))
        #expect(applied.contains(group))
        #expect(applied.contains(PageIndicatorLook.accessibility(page: 1, count: 3)))
    }

    @Test(
        "It draws inside its frame in every theme and direction, and at the largest text size",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.carousel(selection: 0),
            width: 280,
            height: 200,
            family: family,
            direction: direction
        )
        try ComponentDirection.expectDraws(
            Self.carousel(selection: 2).environment(\.dynamicTypeSize, .accessibility5),
            width: 280,
            height: 200,
            family: family,
            direction: direction
        )
    }

    @Test("The space between the pages and the indicator comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(CarouselTokens().spacing(in: theme) == theme.spacing.small)
        #expect(CarouselTokens(spacing: 6).spacing(in: theme)
            == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
