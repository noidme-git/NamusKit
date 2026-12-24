import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The offers an app holds, which a test changes as the app does once an offer's status moves on.
@MainActor
@Observable
final class HeldOffers {
    /// The offers, in the order they show.
    var promotions: [Promotion]
    /// Whether the app shows the list, which it stops doing as the person leaves it.
    var isShown = true

    /// Holds `promotions`.
    init(_ promotions: [Promotion]) {
        self.promotions = promotions
    }
}

/// A list of the offers `offers` holds as they stand, all shown, where `gate` applies and removes them, as wide as a
/// phone.
struct HeldOfferList: View {
    let offers: HeldOffers
    let gate: PromotionWorkGate

    var body: some View {
        Shown(isShown: offers.isShown) {
            PromotionList(
                String("Offers"),
                promotions: offers.promotions,
                collapsedCount: nil,
                onApply: { try await gate.apply($0) },
                onRemove: { await gate.remove($0) }
            )
        }
        .frame(width: 360)
    }
}

/// A failed Apply: what it draws under the offer, how long it stands, and leaving the list while the app works, which
/// never cuts the app's work short, and says nothing of it after.
extension PromotionListTests {
    /// The failure is the only sign on screen that an Apply didn't go through: it has to clear once the app moves on.
    @Test("A failure stands until the app changes that offer or stops giving it; a change to another leaves it")
    func failureCleared() {
        var work = PromotionListWork()
        func fail() {
            _ = work.start(.apply, of: "save-100", at: 1)
            work.end(.failed)
        }
        fail()
        work.promotionsChanged(from: Self.offers, to: Self.offers)
        #expect(work.failed == "save-100", "nothing changed")
        var other = Self.offers
        other[0].detail = Text(verbatim: "Up to ₹2,000 on orders over ₹5,000")
        work.promotionsChanged(from: Self.offers, to: other)
        #expect(work.failed == "save-100", "another offer changed")
        var moved = Self.offers
        moved[1].status = .applied
        work.promotionsChanged(from: Self.offers, to: moved)
        #expect(work.failed == nil, "the app moved the failed offer on")
        fail()
        let gone = Self.offers.filter { $0.id != "save-100" }
        work.promotionsChanged(from: Self.offers, to: gone)
        #expect(work.failed == nil, "the app no longer gives the offer")
        work.promotionsChanged(from: gone, to: Self.offers)
        #expect(work.failed == nil, "back, with nothing failed")
    }

    /// The words under the offer are the one sign on screen that Apply failed; the announcement is VoiceOver's alone.
    @Test("A failed Apply shows its words under the offer until the app changes that offer; another's change keeps it")
    func failureShown() async throws {
        let gate = PromotionWorkGate()
        let held = HeldOffers(Self.offers)
        let heard = HeardAnnouncements()
        let drawn = DrawnAccessibility(
            HeldOfferList(offers: held, gate: gate).environment(\.announcer, Announcer { heard.announce($0) })
        )
        func failureShown() -> Bool {
            drawn.applied.contains(PromotionListLook.failureAccessibility)
        }
        // Other tests draw on the main actor meanwhile, so each wait is for its own sign, not a count of turns.
        func settle(until isDone: () -> Bool) async {
            for _ in 0..<200 where !isDone() {
                await Task.yield()
                drawn.redraw()
            }
        }
        #expect(AccessibilityWords(PromotionListLook.failureAccessibility).label == "Couldn't do that. Try again.")
        #expect(!failureShown(), "nothing failed yet")
        try drawn.activate(named: Self.applyFirst)
        await settle { !gate.applied.isEmpty }
        try #require(gate.applied == ["save-100"], "the app was asked")
        gate.finish(failing: PromotionApplyFailure.declined)
        await settle { failureShown() }
        #expect(failureShown(), "the failure, under the offer")
        #expect(heard.words == ["In progress", "Couldn't do that. Try again."])
        held.promotions[0].detail = Text(verbatim: "Up to ₹2,000 on orders over ₹5,000")
        // The change is drawn on the next update; a few let any work it started end.
        for _ in 0..<5 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(failureShown(), "another offer's change leaves it")
        held.promotions[1].terms = Text(verbatim: "Valid twice for each account, until 31 December.")
        await settle { !failureShown() }
        #expect(!failureShown(), "the app changed the offer, so it no longer stands")
    }

    /// The list awaited the app's Apply in its own task, so leaving it cancelled the app's work: a request that honours
    /// cancellation never reached the app's server, and nothing said so.
    @Test("Leaving the list while the app applies an offer never cuts its work short; a failure isn't announced")
    func leavingRunsOn() async throws {
        let gate = PromotionWorkGate()
        let held = HeldOffers(Self.offers)
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            HeldOfferList(offers: held, gate: gate)
                .log(log.log)
                .environment(\.announcer, Announcer { heard.announce($0) })
        )
        try drawn.activate(named: Self.applyFirst)
        for _ in 0..<20 where gate.applied.isEmpty {
            await Task.yield()
            drawn.redraw()
        }
        #expect(gate.applied == ["save-100"])
        held.isShown = false
        for _ in 0..<5 {
            await Task.yield()
            drawn.redraw()
        }
        gate.finish(failing: PromotionApplyFailure.declined)
        for _ in 0..<20 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(gate.cutShort.isEmpty, "the app's work ran to its end")
        #expect(heard.words == ["In progress"], "no failure announced over the screen the person went back to")
        let own = log.sink.entries.filter { $0.category == PromotionListEvents.category }.map(Written.init)
        #expect(own == [
            Written(.info, "applyTapped index=1"),
            Written(.error, "applyFailed index=1 error=PromotionApplyFailure.declined")
        ], "how it went is written, wherever the person is")
    }
}
