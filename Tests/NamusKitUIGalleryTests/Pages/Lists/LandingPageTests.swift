import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A landing: an aisle's products, a category's aisles, or a sale over the whole shop counting down to its real start
/// and end, warning only before its end, read with its words; its tabs, a page of cards at a time, its best-rated
/// shelf, an empty category, what it writes, and its drawing in both directions.
@MainActor
struct LandingPageTests {
    private static let now = SampleShop.moment

    /// The words no entry may carry: the shop's, and its aisles' names.
    private static var privateWords: [String] {
        PageChecks.shopWords + SampleShop.aisles.map(\.name)
    }

    @Test("A sale is upcoming until its start, live until its end, then ended, changing only at those two moments")
    func salePhases() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = Date(timeIntervalSince1970: 1_800_086_400)
        let sale = SaleEvent(start: start, end: end)
        #expect(sale.phase(at: start.addingTimeInterval(-1)) == .upcoming)
        #expect(sale.phase(at: start) == .live)
        #expect(sale.phase(at: end.addingTimeInterval(-1)) == .live)
        #expect(sale.phase(at: end) == .ended)
        #expect(sale.schedule == MomentsSchedule(moments: [start, end]))
    }

    @Test("Before its start the countdown runs to it, never warning; then to its end, warning in the last hour")
    func countdownLines() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let end = Date(timeIntervalSince1970: 1_800_086_400)
        let sale = SaleEvent(start: start, end: end)
        #expect(sale.countdown(at: start.addingTimeInterval(-60)) == SaleEvent.Line(
            lead: "Sale starts in",
            end: start,
            endedText: "Starting now",
            warningBelow: .zero
        ))
        #expect(sale.countdown(at: start) == SaleEvent.Line(
            lead: "Sale ends in",
            end: end,
            endedText: "Sale ended",
            warningBelow: .seconds(3_600)
        ))
        let ended = sale.countdown(at: end)
        #expect(ended.lead == nil, "once ended, the countdown's own words say so")
        #expect(ended.endedText == "Sale ended")
    }

    @Test("Half an hour before a sale starts its countdown doesn't warn; half an hour before it ends, it does")
    func countdownWarnsOnlyBeforeTheEnd() {
        let hour: TimeInterval = 3_600
        func countdown(_ state: LandingState, openedAgo: TimeInterval) -> [Written] {
            let page = NavigationStack { LandingPage(state: state, now: .now.addingTimeInterval(-openedAgo)) }
            return PageChecks.written(PageChecks.entries(of: page), in: CountdownEvents.category)
        }
        // An upcoming sale starts two and a half hours after the page opens; a live one ends 52 hours after it.
        #expect(countdown(.saleUpcoming, openedAgo: 2 * hour).first == Written(.debug, "appeared phase=running"))
        #expect(countdown(.saleLive, openedAgo: 51.5 * hour).first == Written(.debug, "appeared phase=endingSoon"))
    }

    @Test("VoiceOver hears a sale's countdown as one element led by its words: whether the sale starts or ends then")
    func countdownReading() {
        func leads(_ state: LandingState) -> [String] {
            let drawn = DrawnAccessibility(
                NavigationStack { LandingPage(state: state) }
                    .frame(width: PhoneScreen.width, height: PhoneScreen.height)
            )
            return drawn.applied.compactMap { applied in
                guard applied.element == .combined, case .wordsThenOwn(let words) = applied.label else { return nil }
                return words.spokenEnglish
            }
        }
        let upcoming = leads(.saleUpcoming)
        #expect(upcoming.contains("Sale starts in"))
        #expect(!upcoming.contains("Sale ends in"))
        let live = leads(.saleLive)
        #expect(live.contains("Sale ends in"))
        #expect(!live.contains("Sale starts in"))
        #expect(leads(.saleEnded).allSatisfy { !$0.hasPrefix("Sale") }, "an ended sale's countdown reads its own words")
    }

    @Test("An aisle's landing holds that aisle's products alone, under its name, with no tabs to choose between")
    func aisleLanding() {
        let landing = Landing(aisle: SampleShop.aisle("footwear"))
        #expect(landing.title == "Footwear")
        #expect(landing.picks.map(\.id) == ["p13", "p14"])
        #expect(landing.tabs.isEmpty)
        #expect(landing.sale == nil)
    }

    @Test("Each sale state stands at its phase as the page opens; a category has no sale")
    func saleStates() throws {
        let now = Self.now
        #expect(try #require(Landing(.saleUpcoming, now: now).sale).phase(at: now) == .upcoming)
        #expect(try #require(Landing(.saleLive, now: now).sale).phase(at: now) == .live)
        #expect(try #require(Landing(.saleEnded, now: now).sale).phase(at: now) == .ended)
        #expect(Landing(.category, now: now).sale == nil)
        #expect(Landing(.emptyCategory, now: now).sale == nil)
    }

    @Test("Its tabs are All, then each of its aisles; a tab shows that aisle's products, and All every one")
    func tabs() {
        var landing = Landing(.category, now: Self.now)
        #expect(landing.tabs.map { $0?.name } == [nil, "Clothing", "Accessories", "Footwear"])
        #expect(landing.picks.count == 15)
        landing.tab = SampleShop.aisle("footwear")
        #expect(landing.picks.map(\.id) == ["p13", "p14"])
        landing.tab = nil
        #expect(landing.picks.count == 15)
        #expect(Landing(.saleLive, now: Self.now).tabs.count == 6, "a sale over the whole shop has every aisle")
    }

    @Test("The grid shows twelve cards, then the rest as its end comes into view; a tab chosen starts it again")
    func pages() {
        var landing = Landing(.saleLive, now: Self.now)
        #expect(landing.shown.count == 12)
        #expect(landing.hasMore)
        landing.loadMore()
        #expect(landing.shown.count == 24)
        #expect(!landing.hasMore)
        landing.tab = SampleShop.aisle("clothing")
        #expect(landing.shown.count == 7)
        landing.tab = nil
        #expect(landing.shown.count == 12, "a tab chosen starts the grid at its first page")
    }

    @Test("Its shelf holds its best-rated products, the highest average first and the most rated among equals, six")
    func topRated() {
        let landing = Landing(.category, now: Self.now)
        #expect(landing.topRated.map(\.id) == ["p17", "p13", "p03", "p19", "p01", "p15"])
    }

    @Test("A category with nothing in it shows the empty page and no tabs")
    func emptyCategory() {
        let landing = Landing(.emptyCategory, now: Self.now)
        #expect(landing.phase == .empty)
        #expect(landing.tabs.isEmpty)
        #expect(Landing(.category, now: Self.now).phase == .loaded)
    }

    @Test("Choosing a tab is written by the tab strip, by its place, never by the aisle's name")
    func tabChosen() throws {
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            LandingPage(state: .category).frame(width: PhoneScreen.width, height: PhoneScreen.height).log(log.log)
        )
        try drawn.activate(named: "Accessories")
        let written = log.sink.entries.filter { $0.category == TabStripEvents.category }.map(Written.init)
        #expect(written.contains(Written(.info, "chosen index=2")))
        PageChecks.expectNothingPrivate(in: log.sink.entries, hiding: Self.privateWords)
    }

    @Test(
        "Each state is drawn in the grid template, a sale's with its countdown, and nothing written carries its words",
        arguments: LandingState.allCases
    )
    func states(state: LandingState) {
        let entries = PageChecks.entries(of: NavigationStack { LandingPage(state: state) })
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        let phase = state == .emptyCategory ? "empty" : "loaded"
        #expect(written.first == Written(.notice, "appeared phase=\(phase)"))
        let isSale = [LandingState.saleUpcoming, .saleLive, .saleEnded].contains(state)
        #expect(!PageChecks.written(entries, in: CountdownEvents.category).isEmpty == isSale)
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.privateWords)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: LandingState.allCases)
    func draws(state: LandingState) throws {
        try PhoneScreen.expectDraws(LandingPage(state: state))
    }
}
