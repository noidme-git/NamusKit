import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The shop's deals: each state's deals in their real phase, a tab for each aisle with deals, the day's biggest
/// discounts and what comes next on shelves, Notify Me before a deal starts, what it writes, and its drawing in both
/// directions.
@MainActor
struct DealsPageTests {
    typealias Written = LogCoverageTests.Written

    private static let now = SampleShop.moment

    @Test("Each state's deals stand in their phase from the real start, end and stock", arguments: DealsState.allCases)
    func phases(state: DealsState) {
        let expected: DealCardPhase = switch state {
        case .upcoming: .upcoming
        case .live: .live
        case .almostGone: .almostGone
        case .soldOut: .soldOut
        case .ended: .ended
        }
        let deals = Deals(state, now: Self.now)
        #expect(deals.deals.count == 8)
        #expect(deals.deals.allSatisfy { $0.phase(at: Self.now) == expected })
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
        #expect(deal.summary.price == SampleShop.rupees(539), "40% off ₹899, in whole rupees")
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
        #expect(upcoming.next.title == "Starting Soon")
        #expect(upcoming.next.deals.map(\.id) == ["p04", "p02", "p13", "p07", "p01", "p08"])
        let live = Deals(.live, now: Self.now)
        #expect(live.next.title == "Ending Soon")
        #expect(live.next.deals.map(\.id) == ["p04", "p02", "p13", "p07", "p01", "p08"])
        #expect(Deals(.almostGone, now: Self.now).next.deals.count == 6)
        #expect(Deals(.soldOut, now: Self.now).next.deals.isEmpty, "nothing left to hurry for")
        #expect(Deals(.ended, now: Self.now).next.deals.isEmpty)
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

    @Test(
        "Each state is drawn in the grid template, and nothing written carries the shop's words",
        arguments: DealsState.allCases
    )
    func states(state: DealsState) {
        let entries = PageChecks.entries(of: NavigationStack { DealsPage(state: state, now: Self.now) })
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: DealsState.allCases)
    func draws(state: DealsState) throws {
        try PageChecks.expectDraws(DealsPage(state: state, now: Self.now))
    }
}
