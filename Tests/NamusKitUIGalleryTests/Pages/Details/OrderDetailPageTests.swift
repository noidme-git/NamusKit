import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// An order's page: how far the order has come at each state, a delivery that failed, cancelling before it ships,
/// returning within the window after delivery, what it cost, what each state writes (never the shop's words), and its
/// drawing in both directions and at the largest text size.
@MainActor
struct OrderDetailPageTests {
    private static let now = SampleShop.moment
    @Test("Each state's tracking has reached its stage: those before it done, those after it to come", arguments: [
        (OrderDetailState.placed, [
            "ordered current", "shipped upcoming", "outForDelivery upcoming", "delivered upcoming"
        ]),
        (.shipped, ["ordered complete", "shipped current", "outForDelivery upcoming", "delivered upcoming"]),
        (.outForDelivery, ["ordered complete", "shipped complete", "outForDelivery current", "delivered upcoming"]),
        (.deliveryAttempted, ["ordered complete", "shipped complete", "outForDelivery current", "delivered upcoming"]),
        (.delivered, ["ordered complete", "shipped complete", "outForDelivery complete", "delivered complete"]),
        (.cancelled, ["ordered complete", "cancelled complete", "refund current"]),
        (.returnRequested, [
            "ordered complete", "delivered complete", "returnRequested current", "pickup upcoming", "refund upcoming"
        ])
    ])
    func stages(state: OrderDetailState, stages: [String]) {
        let order = PlacedOrder(state, now: Self.now)
        #expect(order.stages.map { "\($0.id) \($0.step.status)" } == stages)
    }

    @Test("Only a delivery that failed shows a problem, at the stage reached", arguments: OrderDetailState.allCases)
    func problem(state: OrderDetailState) {
        let problems = PlacedOrder(state, now: Self.now).stages.filter { $0.exception != nil }.map(\.id)
        #expect(problems == (state == .deliveryAttempted ? ["outForDelivery"] : []))
    }

    @Test("The tracking's heading says when the order arrives, when it arrived, or what happened instead")
    func arrival() {
        func arrival(_ state: OrderDetailState) -> PlacedOrder.Arrival {
            PlacedOrder(state, now: Self.now).arrival
        }
        for state in [OrderDetailState.placed, .shipped, .outForDelivery, .deliveryAttempted] {
            guard case .expected(let date) = arrival(state) else {
                Issue.record("\(state) arrives as \(arrival(state))")
                continue
            }
            #expect(date > Self.now, "\(state) is still to arrive")
        }
        guard case .delivered(let delivered) = arrival(.delivered),
              case .cancelled(let cancelled) = arrival(.cancelled),
              case .pickup(let pickup) = arrival(.returnRequested) else {
            Issue.record("delivered, cancelled and returned arrive as other kinds")
            return
        }
        #expect(delivered < Self.now)
        #expect(cancelled <= Self.now)
        #expect(pickup > Self.now)
        guard case .expected(let first) = arrival(.outForDelivery),
              case .expected(let again) = arrival(.deliveryAttempted) else { return }
        #expect(again > first, "a delivery that failed is tried again later")
    }

    @Test("An order can be cancelled until it ships; cancelling it shows the refund on its way")
    func cancel() {
        var order = PlacedOrder(.placed, now: Self.now)
        #expect(order.canCancel)
        order.cancel()
        #expect(order.progress == .cancelled)
        #expect(!order.canCancel)
        #expect(order.stages.map(\.id) == ["ordered", "cancelled", "refund"])
        for state in [OrderDetailState.shipped, .outForDelivery, .deliveryAttempted, .delivered, .returnRequested] {
            var later = PlacedOrder(state, now: Self.now)
            #expect(!later.canCancel, "\(state)")
            later.cancel()
            #expect(later == PlacedOrder(state, now: Self.now), "\(state) can't be cancelled once it ships")
        }
    }

    @Test("Delivered items can be returned until the window closes, and a return books the pickup chosen")
    func returns() throws {
        var order = PlacedOrder(.delivered, now: Self.now)
        #expect(order.canReturn)
        let deadline = try #require(order.returnDeadline)
        #expect(deadline > Self.now)
        let pickup = Date(timeIntervalSince1970: 1_796_095_800)
        order.requestReturn(pickup: pickup)
        #expect(order.progress == .returnRequested)
        #expect(order.arrival == .pickup(pickup), "the courier comes in the slot the return's steps chose")
        #expect(order.returnDeadline == nil)
        #expect(!order.canReturn, "a return asked for isn't asked for twice")

        var late = PlacedOrder(.delivered, now: Self.now)
        late.now = deadline
        #expect(!late.canReturn)
        late.requestReturn(pickup: pickup)
        #expect(late.progress == .delivered, "nothing is returned once the window has closed")

        for state in [OrderDetailState.placed, .shipped, .outForDelivery, .deliveryAttempted, .cancelled] {
            #expect(!PlacedOrder(state, now: Self.now).canReturn, "\(state)")
        }
    }

    /// A return says where its refund goes on its own steps, ``ReturnsPage``'s review.
    @Test("Cancelling says first where the money goes back to: the way the order was paid for")
    func refundNotices() {
        let order = PlacedOrder(.placed, now: Self.now)
        #expect(order.paidWith == "bank account")
        #expect(order.cancelNotice == "What you paid goes back to your bank account within five days.")
    }

    @Test("The order cost what checkout charged: the items and delivery, each a line, adding up to the total")
    func cost() {
        let order = PlacedOrder(.shipped, now: Self.now)
        #expect(order.contents.items.map(\.product.id) == ["p03", "p08", "p07"])
        #expect(order.contents.breakdown.map(\.id) == ["items", "discount", "delivery"])
        #expect(order.contents.total == 1_396)
        #expect(order.contents.method?.id == "bankApp")
    }

    @Test("A failed load can be tried again, and shows the order once it loads")
    func reload() {
        var order = PlacedOrder(.failed, now: Self.now)
        #expect(order.phase == .failed)
        order.reload()
        #expect(order.phase == .loaded)
        #expect(PlacedOrder(.loading, now: Self.now).phase == .loading)
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries the shop's words", arguments: [
        (OrderDetailState.placed, "appeared phase=loaded"),
        (.shipped, "appeared phase=loaded"),
        (.outForDelivery, "appeared phase=loaded"),
        (.deliveryAttempted, "appeared phase=loaded"),
        (.delivered, "appeared phase=loaded"),
        (.cancelled, "appeared phase=loaded"),
        (.returnRequested, "appeared phase=loaded"),
        (.loading, "appeared phase=loading"),
        (.failed, "appeared phase=failed")
    ])
    func written(state: OrderDetailState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { OrderDetailPage(state: state) })
        let written = PageChecks.written(entries, in: DetailTemplateEvents.category)
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords)
    }

    @Test("A delivery that failed is written as a problem at its stage, by number, never in its words")
    func problemWritten() {
        let entries = PageChecks.entries(of: NavigationStack { OrderDetailPage(state: .deliveryAttempted) })
        // The timeline writes the stage it's reached as it appears, then the problem at it.
        let reached = Written(.notice, "shown stage=3 status=current")
        let written = PageChecks.written(entries, in: ShipmentTimelineEvents.category)
        #expect(written == [reached, Written(.warning, "problemShown stage=3")])
        #expect(PageChecks.written(
            PageChecks.entries(of: NavigationStack { OrderDetailPage(state: .outForDelivery) }),
            in: ShipmentTimelineEvents.category
        ) == [reached])
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: OrderDetailState.allCases)
    func draws(state: OrderDetailState) throws {
        try PhoneScreen.expectDraws(NavigationStack { OrderDetailPage(state: state) })
    }

    @Test(
        "At the largest text size the page still draws inside a phone's screen, in both directions",
        arguments: [OrderDetailState.placed, .deliveryAttempted, .delivered]
    )
    func largestText(state: OrderDetailState) throws {
        try PhoneScreen.expectDraws(
            NavigationStack { OrderDetailPage(state: state) }.environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("The help that \"Need help?\" opens draws inside a phone's screen, in both directions")
    func help() throws {
        try PhoneScreen.expectDraws(OrderDetailPage.help)
    }

    @Test("VoiceOver reads the page as its template's container, its tracking as a history, and its bar of actions")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: OrderDetailPage(state: .placed).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(StatusTimelineLook.accessibility))
        #expect(applied.contains(ActionBarLook.accessibility))
    }
}
