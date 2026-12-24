import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// An order's outcome: each state's status, a pending payment that settles only when the shop says so, a failed one
/// tried again, what it writes, never the amount or the order's number, and its drawing in both directions.
@MainActor
struct OutcomePageTests {
    @Test("Each state shows its own status: success, failure or pending", arguments: [
        (OutcomeState.paymentSucceeded, OutcomeStatus.success),
        (.paymentFailed, .failure),
        (.paymentPending, .pending),
        (.orderPlaced, .success)
    ])
    func statuses(state: OutcomeState, status: OutcomeStatus) {
        #expect(OutcomeProgress(state).status == status)
    }

    @Test("A pending payment stays pending until the shop confirms it, then reads as paid")
    func pendingSettles() {
        var progress = OutcomeProgress(.paymentPending)
        progress.checked()
        #expect(progress.status == .pending, "never success before the shop says so")
        for _ in 1..<OutcomeProgress.checksToSettle {
            progress.checked()
        }
        #expect(progress.state == .paymentSucceeded)
        #expect(progress.status == .success)
        progress.checked()
        #expect(progress.state == .paymentSucceeded, "a settled outcome stays settled")
    }

    @Test("Only a pending payment refreshes")
    func refreshes() {
        #expect(OutcomeProgress(.paymentPending).refreshes)
        #expect(!OutcomeProgress(.paymentSucceeded).refreshes)
        #expect(!OutcomeProgress(.paymentFailed).refreshes)
        #expect(!OutcomeProgress(.orderPlaced).refreshes)
    }

    @Test("Trying a failed payment again makes it pending, not paid")
    func retry() {
        var progress = OutcomeProgress(.paymentFailed)
        progress.retry()
        #expect(progress.state == .paymentPending)
        var paid = OutcomeProgress(.paymentSucceeded)
        paid.retry()
        #expect(paid.state == .paymentSucceeded)
    }

    @Test("Its facts are the amount, the way to pay where one was chosen, and the day, written in the reader's locale")
    func facts() throws {
        let locale = Locale(identifier: "hi_IN")
        let order = CheckoutOrder(.review)
        let facts = OutcomePage.facts(of: order, in: locale)
        #expect(facts.map(\.id) == ["amount", "method", "date"])
        #expect(facts.first?.value == .shown(SampleShop.amount(order.total)))
        let method = try #require(order.method)
        #expect(facts.dropFirst().first?.value == .shown(Text(verbatim: method.title)))
        let day = SampleShop.moment.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
        #expect(facts.last?.value == .shown(Text(verbatim: day)))
        let unpaid = OutcomePage.facts(of: CheckoutOrder(cart: CartContents(.lines)), in: locale)
        #expect(unpaid.map(\.id) == ["amount", "date"], "no way to pay chosen, so none shown")
    }

    @Test("Continue Shopping shows only where the flow's start gave a way to leave it; a failure keeps Try Again")
    func leaving() {
        // The bar's group and its buttons apply values other parts of a page may apply too, so the bar and its
        // buttons are counted as what a page applies beyond the same page without a way to leave.
        func count(_ value: ViewAccessibility, in page: OutcomePage) -> Int {
            AppliedAccessibilityReading.values(in: page.frame(width: PhoneScreen.width, height: PhoneScreen.height))
                .count { $0 == value }
        }
        let bar = ActionBarLook.accessibility
        let button = ActionBarLook.buttonAccessibility(isLoading: false)
        let placed = OutcomePage(state: .orderPlaced)
        let leavable = OutcomePage(state: .orderPlaced, onLeave: {})
        #expect(count(bar, in: leavable) == count(bar, in: placed) + 1, "with nowhere to leave to, no bar")
        #expect(count(button, in: leavable) == count(button, in: placed) + 1, "Continue Shopping, alone")
        let failed = OutcomePage(state: .paymentFailed)
        let failedLeavable = OutcomePage(state: .paymentFailed, onLeave: {})
        #expect(count(bar, in: failedLeavable) == count(bar, in: failed), "Try Again keeps the bar either way")
        #expect(count(button, in: failedLeavable) == count(button, in: failed) + 1)
    }

    @Test("Each state writes its status, and never the amount, the order's number or the shop's words", arguments: [
        (OutcomeState.paymentSucceeded, "outcome status=success"),
        (.paymentFailed, "outcome status=failure"),
        (.paymentPending, "outcome status=pending"),
        (.orderPlaced, "outcome status=success")
    ])
    func states(state: OutcomeState, outcome: String) {
        let entries = PageChecks.entries(of: OutcomePage(state: state))
        let written = PageChecks.written(entries, in: OutcomeTemplateEvents.category)
        #expect(written.contains(Written(.notice, outcome)))
        PageChecks.expectNothingPrivate(
            in: entries,
            hiding: PageChecks.shopWords + ["1347", "1,347", "1396", "1,396"]
        )
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: OutcomeState.allCases
    )
    func draws(state: OutcomeState) throws {
        try PhoneScreen.expectDraws(OutcomePage(state: state))
    }

    /// The bar's group applies the same value as the frame, so ``leaving()`` counts it against the page without it.
    @Test("The outcome is drawn in its template's frame, a container for VoiceOver")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: OutcomePage(state: .orderPlaced, onLeave: {})
                .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
