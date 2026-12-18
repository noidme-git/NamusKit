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

    @Test("A person's swipe comes to rest on a new page as theirs, the app's move as the app's, a spring back on none")
    func scrollPhases() {
        var scroll = CarouselScroll(settledPage: 0)
        // A person drags, lets go, and the fling settles on the next page.
        #expect(scroll.step(.interacting, restingOn: 0) == nil)
        #expect(scroll.step(.decelerating, restingOn: 1) == nil)
        #expect(scroll.isPersonScrolling)
        #expect(scroll.step(.idle, restingOn: 1) == CarouselArrival(page: 1, byPerson: true))
        #expect(scroll == CarouselScroll(settledPage: 1, isPersonScrolling: false))
        // The app, or the indicator, moves it: the scroll animates there, and comes to rest as theirs.
        #expect(scroll.step(.animating, restingOn: 1) == nil)
        #expect(scroll.step(.idle, restingOn: 2) == CarouselArrival(page: 2, byPerson: false))
        // A drag that springs back to the page it left arrives nowhere.
        #expect(scroll.step(.tracking, restingOn: 2) == nil)
        #expect(scroll.step(.idle, restingOn: 2) == nil)
        #expect(scroll == CarouselScroll(settledPage: 2, isPersonScrolling: false))
        // At rest on no page, such as while the pages change, nothing moves.
        #expect(scroll.step(.idle, restingOn: nil) == nil)
        #expect(scroll.settledPage == 2)
    }

    @Test("Coming to rest on another page selects it: written at debug, and at info when a person swiped")
    func settling() {
        let log = ComponentLog()
        let events = CarouselEvents(log: log.log)
        let selection = HeldValue(0)
        CarouselLook.arrive(CarouselArrival(page: 1, byPerson: true), selection: selection.binding, events: events)
        #expect(selection.value == 1)
        // The app or the indicator moved it: the scroll settles there, and only the page is written.
        CarouselLook.arrive(CarouselArrival(page: 2, byPerson: false), selection: selection.binding, events: events)
        #expect(selection.value == 2)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "settled page=1"),
            LogCoverageTests.Written(.info, "swiped page=1"),
            LogCoverageTests.Written(.debug, "settled page=2")
        ])
    }

    @Test("When the app changes the pages, it stays on the page it showed, the selection following it, if it's there")
    func pagesChange() {
        // The selection names the page the scroll rested on, as it does once the scroll settles.
        func rest(_ ids: [String], at position: String?, selection: Int) -> CarouselRest<String> {
            CarouselLook.rest(in: ids, position: position, settledPage: selection, selection: selection)
        }
        // A page added before the side one: the side shows still, now third.
        #expect(rest(["new", "front", "side", "back"], at: "side", selection: 1)
            == CarouselRest(page: 2, position: "side", selection: 2))
        // The page before it removed: the side shows still, now first.
        #expect(rest(["side", "back"], at: "side", selection: 1)
            == CarouselRest(page: 0, position: "side", selection: 0))
        // The pages after it changed: nothing moves.
        #expect(rest(["front", "side"], at: "side", selection: 1)
            == CarouselRest(page: 1, position: "side", selection: nil))
        // The side page removed: the selection's page shows, the nearest end for one past the pages.
        #expect(rest(["front", "back"], at: "side", selection: 1)
            == CarouselRest(page: 1, position: "back", selection: nil))
        #expect(rest(["front"], at: "back", selection: 2) == CarouselRest(page: 0, position: "front", selection: nil))
        // Pages that arrive after the carousel showed none: the selection's page.
        #expect(rest(["front", "side", "back"], at: nil, selection: 2)
            == CarouselRest(page: 2, position: "back", selection: nil))
        // Every page removed.
        #expect(rest([], at: "side", selection: 1) == CarouselRest(page: 0, position: nil, selection: nil))
    }

    /// The pages' handler kept the page showing by its identity and moved the selection back to it, undoing the app's
    /// own move to another page in the same change, where SwiftUI ran it before the selection's.
    @Test("Where the app changes the pages and the selection at once, the selection's page shows, whatever runs first")
    func pagesAndSelectionChange() {
        // A photo two colours share, third, shows; the app picks another colour's photos and its first, at once.
        let colour = ["blue-front", "blue-back", "lifestyle"]
        #expect(CarouselLook.rest(in: colour, position: "lifestyle", settledPage: 2, selection: 0)
            == CarouselRest(page: 0, position: "blue-front", selection: nil), "the pages' change runs first")
        #expect(CarouselLook.rest(in: colour, position: "blue-front", settledPage: 2, selection: 0)
            == CarouselRest(page: 0, position: "blue-front", selection: nil), "the selection's change ran first")
        // The selection moved past the new pages: the nearest end, the selection left to the app.
        #expect(CarouselLook.rest(in: colour, position: "lifestyle", settledPage: 2, selection: 7)
            == CarouselRest(page: 2, position: "lifestyle", selection: nil))
    }

    @Test("A page the app adds before the one showing keeps that page showing: the app's selection follows it")
    func pagesChangeDrawn() {
        let selection = HeldValue(1)
        func carousel(_ ids: [String]) -> some View {
            Carousel(String("Photos"), ids.map(Page.init), selection: selection.binding) { page in
                Text(verbatim: page.id)
            }
            .frame(width: 240, height: 160)
        }
        let stage = Stage(carousel(["front", "side", "back"]))
        stage.show(carousel(["new", "front", "side", "back"]))
        #expect(selection.value == 2, "the side page, now third")
        // Drawn offscreen, the scroll view doesn't scroll to the page it shows, so what follows a page the scroll
        // moved to is the rule's, which the test above checks.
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
    func drawsInside(family: Theme.Family, direction: LayoutDirection) throws {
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

    /// The pages are in a lazy stack, which a drawing offscreen doesn't build, so where the first page draws is the
    /// scroll view's to keep; the indicator under them, drawn, shows the first page at the same edge.
    @Test(
        "Its indicator shows the first page at the leading edge: the left, or the right right to left",
        arguments: Theme.Family.allCases
    )
    func indicatorMirrors(family: Theme.Family) throws {
        let carousel = Carousel(String("Photos"), Self.pages, selection: .constant(0), style: .segments(progress: 1)) {
            Text(verbatim: $0.id)
        }
        .frame(width: 240, height: 160)
        let fill = family.theme.palette(for: .light).accent.text
        for direction in ComponentDirection.directions {
            try ComponentDirection.expect(fill, isLeading: true, in: carousel, family: family, direction: direction)
        }
    }

    @Test("The space between the pages and the indicator comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(CarouselTokens().spacing(in: theme) == theme.spacing.small)
        #expect(CarouselTokens(spacing: 6).spacing(in: theme)
            == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
