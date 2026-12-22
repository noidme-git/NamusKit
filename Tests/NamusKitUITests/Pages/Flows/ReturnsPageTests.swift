import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Returning an order's items: which items and why, an item that can't be returned, a pickup slot, the refund with
/// the fee a change of mind costs as a line of its own from the first step, the request made once, what it writes,
/// and its drawing in both directions.
@MainActor
struct ReturnsPageTests {
    typealias Written = LogCoverageTests.Written

    @Test("It starts at the items, none chosen, and goes on once an item that can be returned and a reason are chosen")
    func items() {
        var request = ReturnRequest(.items)
        #expect(request.step == 0)
        #expect(request.chosen.isEmpty, "nothing is chosen for a person")
        #expect(request.reasonID == nil)
        #expect(!request.canContinue)
        request.chosen = ["p03"]
        #expect(!request.canContinue, "a reason is needed too")
        request.reasonID = "doesNotFit"
        #expect(request.canContinue)
    }

    @Test("An item that can't be returned says why, and choosing it alone can't take the return on")
    func notReturnable() throws {
        var request = ReturnRequest(.items)
        let mug = try #require(request.lines.first { $0.id == "p08" })
        let tote = try #require(request.lines.first { $0.id == "p03" })
        #expect(request.reason(for: mug) != nil)
        #expect(request.reason(for: tote) == nil)
        request.chosen = ["p08"]
        request.reasonID = "damaged"
        #expect(request.returning.isEmpty)
        #expect(!request.canContinue)
    }

    @Test("The refund is the items chosen, less the pickup fee only for a change of mind, each a line of its own")
    func refund() {
        var request = ReturnRequest(.items)
        request.chosen = ["p03", "p07"]
        request.reasonID = "damaged"
        #expect(request.summary.map(\.id) == ["items"])
        #expect(request.refund == 998)
        request.reasonID = "changedMind"
        #expect(request.summary.map(\.id) == ["items", "pickupFee"])
        #expect(request.refund == 949)
        #expect(request.summary.reduce(0) { $0 + $1.amount } == request.refund)
        #expect(ReturnRequest(.feeCharged).summary.map(\.id) == ["items", "pickupFee"])
        #expect(ReturnRequest(.review).summary.map(\.id) == ["items"])
    }

    @Test("No pickup fee is charged while nothing goes back, so the refund is never less than nothing")
    func noFeeWithoutItems() {
        var request = ReturnRequest(.items)
        request.reasonID = "changedMind"
        #expect(request.fee == 0)
        #expect(request.refund == 0)
        #expect(request.summary.map(\.id) == ["items"])
        request.chosen = ["p03"]
        #expect(request.fee == ReturnRequest.pickupFee, "once an item goes back, a change of mind costs the fee")
        request.chosen = []
        #expect(request.refund == 0, "and unchoosing every item takes it off again")
    }

    @Test("A pickup slot that's full can't be chosen, and the pickup step goes on once an open one is")
    func pickup() throws {
        var request = ReturnRequest(.pickup)
        #expect(request.step == 1)
        #expect(request.slotID == nil)
        #expect(!request.canContinue)
        let full = try #require(ReturnRequest.slots.first { $0.availability == .full })
        request.slotID = full.id
        #expect(!request.canContinue)
        let open = try #require(ReturnRequest.slots.first { $0.availability == .available })
        request.slotID = open.id
        #expect(request.canContinue)
    }

    @Test("Each step shows as done, current or to come, and only a step that's done can be gone back to")
    func steps() {
        var request = ReturnRequest(.pickup)
        #expect(request.steps.map(\.status) == [.complete, .current, .upcoming])
        request.goBack(to: "review")
        #expect(request.step == 1)
        request.goBack(to: "items")
        #expect(request.step == 0)
    }

    @Test("The return is requested only from the last step, with every choice made, and only once")
    func requesting() {
        var request = ReturnRequest(.pickup)
        #expect(!request.canRequest)
        request.request()
        #expect(!request.isRequested)
        var review = ReturnRequest(.review)
        #expect(review.canRequest)
        review.request()
        #expect(review.isRequested)
        #expect(!review.canRequest, "once requested, it can't be requested again")
        #expect(ReturnRequest(.requested).isRequested)
    }

    @Test("Requesting the return gives when the courier comes, for the order it's from, and nothing a second time")
    func requestGivesPickup() {
        var review = ReturnRequest(.review)
        // Tuesday 1 December 2026, 09:00 in India: the morning slot the review state chose.
        #expect(review.request() == Date(timeIntervalSince1970: 1_796_095_800))
        #expect(review.request() == nil, "a return requested once isn't requested again")
        var early = ReturnRequest(.pickup)
        #expect(early.request() == nil, "a return isn't requested before its last step")
    }

    @Test(
        "Each state is drawn as its step or the outcome, and nothing written carries the shop's words",
        arguments: ReturnsState.allCases
    )
    func states(state: ReturnsState) {
        let entries = PageChecks.entries(of: NavigationStack { ReturnsPage(state: state) })
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords + ["998", "949"])
        let applied = AppliedAccessibilityReading.values(
            in: ReturnsPage(state: state).frame(width: PageChecks.width, height: PageChecks.wholeHeight)
        )
        let choosesItems = applied.contains(ChoiceGroupLook.accessibility(title: Text(verbatim: "Return which items")))
        let sections = applied.count { $0 == SectionHeaderLook.titleAccessibility }
        switch state {
        case .items:
            #expect(PageChecks.written(entries, in: StepFlowTemplateEvents.category).first
                == Written(.notice, "appeared phase=loaded"))
            #expect(choosesItems)
        case .pickup:
            #expect(!choosesItems)
            #expect(sections == 0)
        case .review, .feeCharged:
            #expect(!choosesItems)
            #expect(sections == 3, "Returning, Pickup and Refund to, each a heading")
        case .requested:
            let outcome = PageChecks.written(entries, in: OutcomeTemplateEvents.category)
            #expect(outcome.contains(Written(.notice, "outcome status=success")))
            #expect(PageChecks.written(entries, in: StepFlowTemplateEvents.category).isEmpty)
        }
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: ReturnsState.allCases)
    func draws(state: ReturnsState) throws {
        try PageChecks.expectDraws(ReturnsPage(state: state))
    }
}
