import Foundation
import Testing
@testable import NamusKitPurchases

/// Whether a report of a purchase is news: its state against the one handled last, and its signing date against that
/// report's, so an earlier copy never undoes a later change.
@Suite("Handled purchases")
struct HandledPurchasesTests {
    let granted = Sample.purchase(4, of: Sample.coins, signedAt: Sample.start)
    let refunded = Sample.purchase(4, of: Sample.coins, signedAt: Sample.start + 60, revokedAt: Sample.start + 60)

    @Test func aPurchaseNeverHandledIsHandled() {
        let handled = HandledPurchases()

        #expect(handled.verdict(on: granted) == .handle(reversesRefund: false))
    }

    @Test func theStateHandledLastIsSkipped() {
        var handled = HandledPurchases()
        handled.record(granted)

        #expect(handled.verdict(on: granted) == .alreadyHandled)
    }

    @Test func aRefundAfterThePurchaseIsHandled() {
        var handled = HandledPurchases()
        handled.record(granted)

        #expect(handled.verdict(on: refunded) == .handle(reversesRefund: false))
    }

    @Test func anEarlierCopyOfARefundedPurchaseIsOutdated() {
        var handled = HandledPurchases()
        handled.record(granted)
        handled.record(refunded)

        #expect(handled.verdict(on: granted) == .outdated)
    }

    @Test func aReversalSignedAfterTheRefundGivesThePurchaseBack() {
        var handled = HandledPurchases()
        handled.record(granted)
        handled.record(refunded)
        var reversed = granted
        reversed.signedDate = Sample.start + 120

        #expect(handled.verdict(on: reversed) == .handle(reversesRefund: true))
    }

    @Test func aLargerShareRefundedLaterIsAChange() {
        var oneOfThree = refunded
        oneOfThree.revocationPercentage = Decimal(string: "33.333")
        var twoOfThree = oneOfThree
        twoOfThree.revocationPercentage = Decimal(string: "66.667")
        twoOfThree.signedDate = Sample.start + 120
        var handled = HandledPurchases()
        handled.record(oneOfThree)

        #expect(handled.verdict(on: twoOfThree) == .handle(reversesRefund: false))
        #expect(handled.verdict(on: oneOfThree) == .alreadyHandled)
    }

    @Test func reportsSignedAtOnceDifferOnlyByTheirState() {
        var handled = HandledPurchases()
        let sameMomentRefund = Sample.purchase(4, of: Sample.coins, revokedAt: Sample.start + 60)
        handled.record(granted)

        #expect(sameMomentRefund.signedDate == granted.signedDate)
        #expect(handled.verdict(on: sameMomentRefund) == .handle(reversesRefund: false))
    }

    @Test func aStateSkippedAsHandledStillMovesTheSigningDateOn() {
        var handled = HandledPurchases()
        handled.record(granted)
        var signedAgain = granted
        signedAgain.signedDate = Sample.start + 300
        handled.record(signedAgain)

        #expect(handled.verdict(on: refunded) == .outdated)
    }

    @Test func eachPurchaseIsJudgedOnItsOwn() {
        var handled = HandledPurchases()
        handled.record(refunded)

        #expect(handled.verdict(on: Sample.purchase(5, of: Sample.coins)) == .handle(reversesRefund: false))
    }
}
