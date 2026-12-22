import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The shop's home: the modules it shows signed in and out, where things go, its tabs, an aisle's tile opening its
/// landing, its endless grid, a quick shop's cart on its cards, its loading, offline and failed pages, its hero
/// pausing, what it writes, and its drawing in both directions.
@MainActor
struct HomePageTests {
    typealias Written = LogCoverageTests.Written

    /// The words no entry may carry: the shop's, and its aisles' names.
    private static var privateWords: [String] {
        PageChecks.shopWords + SampleShop.aisles.map(\.name)
    }

    @Test("Signed in, the home holds the hero, what was viewed, the aisles, the offers and what was bought before")
    func modules() {
        let personal: [HomeModule] = [.hero, .keepShopping, .aisles, .offers, .buyAgain]
        #expect(HomeFeed(.signedIn).modules == personal)
        #expect(HomeFeed(.locationNotSet).modules == personal)
        #expect(HomeFeed(.quickCommerce).modules == personal)
        #expect(
            HomeFeed(.signedOut).modules == [.hero, .signIn, .aisles, .offers],
            "signed out, nothing made for the person shows, and the home asks them to sign in"
        )
    }

    @Test("Where things go: an address's name and code, a code typed while signed out, or a request to add one")
    func place() {
        var feed = HomeFeed(.signedIn)
        #expect(feed.placeTitle == "Deliver to Meera, 560034")
        #expect(feed.placeStatus == .set)
        #expect(HomeFeed(.signedOut).placeTitle == "Deliver to 560034")
        let notSet = HomeFeed(.locationNotSet)
        #expect(notSet.placeTitle == "Add a delivery address")
        #expect(notSet.placeStatus == .notSet)
        #expect(HomeFeed(.quickCommerce).placeTitle == "Delivery in 12 minutes to Meera, 560034")
        feed.addressID = "work"
        #expect(feed.placeTitle == "Deliver to Meera, 411014", "choosing another address names it")
    }

    @Test("Its tabs are All, then each aisle; a tab shows that aisle's products, and All every one")
    func tabs() {
        var feed = HomeFeed(.signedIn)
        #expect(feed.tabs.map { $0?.name } == [nil, "Clothing", "Accessories", "Home", "Footwear", "Fitness"])
        #expect(feed.picks.count == 24)
        feed.tab = SampleShop.aisle("home")
        #expect(feed.picks.map(\.id) == ["p07", "p08", "p09", "p10", "p11", "p12", "p20", "p21"])
    }

    @Test("An aisle's tile opens that aisle's own landing, with its products alone, never every product")
    func aisleDestination() throws {
        let landings = PageChecks.stored(Landing.self, in: HomeDestination.aisle("footwear").page)
        #expect(landings.count == 1)
        let landing = try #require(landings.first)
        #expect(landing.title == "Footwear")
        #expect(landing.picks.map(\.id) == ["p13", "p14"])
    }

    @Test("The grid shows twelve cards, then twelve more as its end comes into view, until every product shows")
    func endlessGrid() {
        var feed = HomeFeed(.signedIn)
        #expect(feed.shown.count == 12)
        #expect(feed.hasMore)
        feed.loadMore()
        #expect(feed.shown.count == 24)
        #expect(!feed.hasMore)
        feed.tab = nil
        #expect(feed.shown.count == 12, "a tab chosen starts the grid again")
    }

    @Test("A quick shop's cards count what's in the cart; a count of none takes it out, and adding puts one in")
    func quickCart() {
        var feed = HomeFeed(.quickCommerce)
        #expect(feed.isQuick)
        #expect(!HomeFeed(.signedIn).isQuick)
        #expect(feed[quantity: "p07"] == 2)
        #expect(feed.isInCart("p08"))
        feed[quantity: "p08"] = 0
        #expect(!feed.isInCart("p08"))
        feed.add("p01")
        #expect(feed[quantity: "p01"] == 1)
    }

    @Test("Loading, offline with what it last had, and a failure that loads again once tried")
    func phases() {
        #expect(HomeFeed(.signedIn).phase == .loaded)
        #expect(HomeFeed(.loading).phase == .loading)
        #expect(HomeFeed(.offline).phase == .offline(lastUpdated: SampleShop.moment))
        var failed = HomeFeed(.failed)
        #expect(failed.phase == .failed)
        failed.reload()
        #expect(failed.phase == .loaded)
    }

    @Test("Its hero moves on by itself until a person pauses it, which the carousel writes as a person's pause")
    func heroPaused() throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            HomePage(state: .signedIn).frame(width: PageChecks.width, height: PageChecks.wholeHeight).log(log.log)
        )
        try drawn.activate { $0 == CarouselAutoAdvanceTests.pauseButton }
        let written = log.sink.entries.filter { $0.category == CarouselEvents.category }.map(Written.init)
        #expect(written.contains(Written(.info, "paused")))
        PageChecks.expectNothingPrivate(in: log.sink.entries, hiding: Self.privateWords)
    }

    @Test(
        "Each state is drawn in the grid template, and nothing written carries the shop's words",
        arguments: HomeState.allCases
    )
    func states(state: HomeState) {
        let entries = PageChecks.entries(of: NavigationStack { HomePage(state: state) })
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        let phase = switch state {
        case .loading: "loading"
        case .offline: "offline"
        case .failed: "failed"
        default: "loaded"
        }
        #expect(written.first == Written(.notice, "appeared phase=\(phase)"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.privateWords)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: HomeState.allCases)
    func draws(state: HomeState) throws {
        try PageChecks.expectDraws(HomePage(state: state))
    }
}
