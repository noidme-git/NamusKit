import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The shop's deals: each state's deals in their real phase, a tab for each aisle with deals, the day's biggest
/// discounts and what comes next on shelves, Notify Me before a deal starts, the page and its cards on one time, what
/// it writes, and its drawing in both directions.
@MainActor
struct DealsPageTests {
    private static let now = SampleShop.moment
    private static let hour: TimeInterval = 3_600

    /// The phase every deal stands in, in `state`, as the page opens.
    private static func phase(of state: DealsState) -> DealCardPhase {
        switch state {
        case .upcoming: .upcoming
        case .live: .live
        case .almostGone: .almostGone
        case .soldOut: .soldOut
        case .ended: .ended
        }
    }

    @Test("Each state's deals stand in their phase from the real start, end and stock", arguments: DealsState.allCases)
    func phases(state: DealsState) {
        let deals = Deals(state, now: Self.now)
        #expect(deals.deals.count == 8)
        #expect(deals.deals.allSatisfy { $0.phase(at: Self.now) == Self.phase(of: state) })
    }

    @Test("Almost gone shows what's really left, and the share claimed shows only once a deal has opened")
    func stockAndClaims() {
        let almostGone = Deals(.almostGone, now: Self.now)
        #expect(almostGone.deals.map(\.stock).allSatisfy { stock in
            if case .limited(let remaining) = stock { (1...5).contains(remaining) } else { false }
        })
        #expect(Deals(.upcoming, now: Self.now).deals.allSatisfy { $0.claimed == nil })
        #expect(Deals(.live, now: Self.now).deals.allSatisfy { $0.claimed != nil })
        // A deal's price is lower than the product's own, which shows struck through beside it.
        let deal = Deals(.live, now: Self.now).deals[0]
        #expect(deal.summary.price == Pricing(SampleShop.rupees(539)), "40% off ₹899, in whole rupees")
        #expect(deal.summary.originalPrice == SampleShop.rupees(deal.product.price))
    }

    @Test("The tabs are All, then each aisle with a deal; a tab holds only its aisle's deals")
    func tabs() {
        var deals = Deals(.live, now: Self.now)
        #expect(deals.tabs.map { $0?.id } == [nil, "clothing", "accessories", "home", "footwear", "fitness"])
        #expect(deals.picks.count == 8)
        deals.tab = SampleShop.aisle("home")
        #expect(deals.picks.map(\.id) == ["p07", "p08"])
    }

    @Test("Deal of the Day holds the four biggest discounts, the biggest first")
    func featured() {
        #expect(Deals(.live, now: Self.now).featured.map(\.id) == ["p04", "p13", "p01", "p08"])
    }

    @Test("The second shelf holds what comes next: the soonest start, then the soonest end; none once none can be had")
    func next() {
        let upcoming = Deals(.upcoming, now: Self.now)
        #expect(upcoming.next(at: Self.now).title == "Starting Soon")
        #expect(upcoming.next(at: Self.now).deals.map(\.id) == ["p04", "p02", "p13", "p07", "p01", "p08"])
        let live = Deals(.live, now: Self.now)
        #expect(live.next(at: Self.now).title == "Ending Soon")
        #expect(live.next(at: Self.now).deals.map(\.id) == ["p04", "p02", "p13", "p07", "p01", "p08"])
        #expect(Deals(.almostGone, now: Self.now).next(at: Self.now).deals.count == 6)
        #expect(Deals(.soldOut, now: Self.now).next(at: Self.now).deals.isEmpty, "nothing left to hurry for")
        #expect(Deals(.ended, now: Self.now).next(at: Self.now).deals.isEmpty)
    }

    /// The shelf kept the moment the page opened: a deal that had started stayed on Starting Soon, and one that had
    /// ended on Ending Soon.
    @Test("An hour on, the deal that started leaves Starting Soon, and the deal that ended leaves Ending Soon")
    func nextMovesOn() {
        let later = Self.now.addingTimeInterval(Self.hour + 1)
        let upcoming = Deals(.upcoming, now: Self.now).next(at: later)
        #expect(upcoming.title == "Starting Soon")
        #expect(upcoming.deals.map(\.id) == ["p02", "p13", "p07", "p01", "p08", "p03"])
        let live = Deals(.live, now: Self.now).next(at: later)
        #expect(live.title == "Ending Soon")
        #expect(live.deals.map(\.id) == ["p02", "p13", "p07", "p01", "p08", "p03"])
    }

    @Test("The page draws again as it shows, then at each deal's start and end still to come")
    func schedule() {
        let hours = (1...8).map { Self.now.addingTimeInterval(Double($0) * Self.hour) }
        // While the sale runs, every deal started two hours ago, and each ends on its own hour.
        let live = Deals(.live, now: Self.now)
        #expect(live.schedule.entries(from: Self.now, mode: .normal) == [Self.now] + hours)
        // Before it, each starts on its own hour, then ends a day later.
        let upcoming = Deals(.upcoming, now: Self.now).schedule.entries(from: Self.now, mode: .normal)
        #expect(upcoming == [Self.now] + hours + hours.map { $0.addingTimeInterval(24 * Self.hour) })
        let page = DealsPage(state: .live, now: Self.now)
        #expect(PageChecks.stored(MomentsSchedule.self, in: page.body) == [live.schedule])
    }

    /// Notify Me read the moment the page opened, while each card moved on with the real clock: an hour later, a card
    /// counting down to its end still had Notify Me under it.
    @Test("The page and its cards keep one time: a deal that started since the page opened no longer offers Notify Me")
    func oneClock() {
        let log = ComponentLog()
        // The soonest deal starts an hour after the page opens: a minute ago.
        let opened = Date.now.addingTimeInterval(-(Self.hour + 60))
        let applied = AppliedAccessibilityReading.values(
            in: NavigationStack { DealsPage(state: .upcoming, now: opened) }
                .frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
                .log(log.log)
        )
        let cards = PageChecks.written(log.sink.entries, in: DealCardEvents.category)
        #expect(cards.contains(Written(.debug, "appeared phase=live")), "the deal that started is drawn")
        let upcoming = cards.count { $0 == Written(.debug, "appeared phase=upcoming") }
        #expect(upcoming > 0)
        let notify = applied.count { $0 == ChipToggle.accessibility(isOn: false) }
        #expect(notify == upcoming, "a Notify Me under each deal still to start, and none under one that started")
    }

    @Test("Notify Me is offered only before a deal starts, and turns on and off")
    func notify() {
        var upcoming = Deals(.upcoming, now: Self.now)
        #expect(upcoming.offersNotify("p01", at: Self.now))
        #expect(!upcoming[isNotified: "p01"])
        upcoming[isNotified: "p01"] = true
        #expect(upcoming[isNotified: "p01"])
        upcoming[isNotified: "p01"] = false
        #expect(!upcoming[isNotified: "p01"])
        #expect(!Deals(.live, now: Self.now).offersNotify("p01", at: Self.now))
        #expect(!Deals(.ended, now: Self.now).offersNotify("p01", at: Self.now))
    }

    /// The page opened at the sample's fixed moment, weeks before the real one its cards read: every card drew ended.
    @Test(
        "Each state is drawn in the grid template, its cards in the state's phase; nothing written carries shop words",
        arguments: DealsState.allCases
    )
    func states(state: DealsState) {
        // The deals' starts and ends are set from the moment the page opens, which the cards read as they draw.
        let entries = PageChecks.entries(of: NavigationStack { DealsPage(state: state, now: .now) })
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        let cards = PageChecks.written(entries, in: DealCardEvents.category).filter { $0.message.hasPrefix("appeared") }
        #expect(!cards.isEmpty)
        #expect(cards.allSatisfy { $0 == Written(.debug, "appeared phase=\(Self.phase(of: state).rawValue)") })
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: DealsState.allCases)
    func draws(state: DealsState) throws {
        try PhoneScreen.expectDraws(DealsPage(state: state, now: .now))
    }
}
