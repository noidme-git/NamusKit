import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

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

    @Test("Each state writes its status, and never the amount, the order's number or the shop's words", arguments: [
        (OutcomeState.paymentSucceeded, "outcome status=success"),
        (.paymentFailed, "outcome status=failure"),
        (.paymentPending, "outcome status=pending"),
        (.orderPlaced, "outcome status=success")
    ])
    func states(state: OutcomeState, outcome: String) {
        let entries = PageChecks.entries(of: OutcomePage(state: state))
        let written = PageChecks.written(entries, in: OutcomeTemplateEvents.category)
        #expect(written.contains(LogCoverageTests.Written(.notice, outcome)))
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
        try PageChecks.expectDraws(OutcomePage(state: state))
    }

    @Test("VoiceOver reads the outcome as its template's container, with its bar of actions")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: OutcomePage(state: .orderPlaced).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(ActionBarLook.accessibility))
    }
}
