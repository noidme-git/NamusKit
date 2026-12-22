import Foundation
import Testing
@testable import NamusKitPurchases

/// The App Store reports only the latest purchase of each non-renewing subscription among the current entitlements;
/// the earlier ones come from the transaction history, so time bought ahead isn't lost.
@Suite("Non-renewing subscriptions from the history")
struct NonRenewingHistoryTests {
    let lifetime = Sample.purchase(1)
    let firstPass = Sample.purchase(2, of: Sample.seasonPass, purchasedAt: Sample.start)
    let secondPass = Sample.purchase(3, of: Sample.seasonPass, purchasedAt: Sample.start + 86_400)

    @Test func everyPurchaseOfAPassIsKeptWhenOnlyTheLatestIsCurrent() {
        let current: [Verification<Purchase>] = [.verified(lifetime), .verified(secondPass)]

        let merged = current.mergingNonRenewingPurchases(from: [.verified(firstPass), .verified(secondPass)])

        #expect(merged == [.verified(lifetime), .verified(firstPass), .verified(secondPass)])
        #expect(Entitlements(purchases: merged.map(\.unsafeValue)).nonRenewingPurchases == [firstPass, secondPass])
    }

    @Test func aRefundedPassFromTheHistoryIsLeftOut() {
        let refunded = Sample.purchase(2, of: Sample.seasonPass, revokedAt: Sample.start + 60)
        let current: [Verification<Purchase>] = [.verified(secondPass)]

        let merged = current.mergingNonRenewingPurchases(from: [.verified(refunded), .verified(secondPass)])

        #expect(merged == [.verified(secondPass)])
    }

    @Test func theHistoryAddsNothingButPasses() {
        let current: [Verification<Purchase>] = [.verified(lifetime)]
        let renewal = Sample.purchase(4, of: Sample.monthly, expiresAt: Sample.start + 60)

        let merged = current.mergingNonRenewingPurchases(from: [.verified(renewal), .verified(Sample.purchase(5))])

        #expect(merged == [.verified(lifetime)])
    }

    @Test func anUnverifiedPassStaysUnverifiedForTheCenterToLeaveOut() {
        let current: [Verification<Purchase>] = []

        let merged = current.mergingNonRenewingPurchases(from: [.unverified(firstPass)])

        #expect(merged == [.unverified(firstPass)])
    }
}

/// A marketplace reads the whole transaction history only while the non-renewing subscriptions it has met may not name
/// every one in it: at its first read, and at the first that begins after a sync. Otherwise it reads only theirs.
@Suite("The part of the history a read reads")
struct NonRenewingHistoryPartTests {
    let pass = Sample.purchase(2, of: Sample.seasonPass)
    let lifetime = Sample.purchase(1)
    let renewal = Sample.purchase(4, of: Sample.monthly, expiresAt: Sample.start + 60)

    /// The history once a whole read in which `met` were met has finished.
    func history(afterAWholeReadMeeting met: [Purchase]) -> NonRenewingHistory {
        var history = NonRenewingHistory()
        let whole = history.partToRead
        for purchase in met {
            history.note(purchase)
        }
        history.finishRead(of: whole)
        return history
    }

    @Test func theFirstReadReadsTheWholeHistory() {
        #expect(NonRenewingHistory().partToRead.isWhole)
    }

    @Test func afterAWholeReadOnlyTheNonRenewingSubscriptionsMetAreRead() {
        let history = history(afterAWholeReadMeeting: [lifetime, pass, renewal])

        #expect(history.partToRead == .subscriptions(["season.pass"]))
    }

    @Test func afterAWholeReadThatMetNoneNoHistoryIsRead() {
        let history = history(afterAWholeReadMeeting: [lifetime, renewal])

        #expect(history.partToRead == .subscriptions([]))
    }

    @Test func aSubscriptionMetAfterTheWholeReadIsReadFromThen() {
        var history = history(afterAWholeReadMeeting: [])

        history.note(pass)

        #expect(history.partToRead == .subscriptions(["season.pass"]))
    }

    @Test func aSyncHasTheNextReadReadTheWholeHistoryAndKeepsWhatWasMet() {
        var history = history(afterAWholeReadMeeting: [pass])

        history.noteSync()
        let afterSync = history.partToRead
        history.finishRead(of: afterSync)

        #expect(afterSync.isWhole)
        #expect(history.partToRead == .subscriptions(["season.pass"]))
    }

    @Test func aWholeReadThatASyncOvertookDoesNotCount() {
        var history = NonRenewingHistory()
        let whole = history.partToRead

        history.noteSync()
        history.finishRead(of: whole)

        #expect(history.partToRead.isWhole)
    }

    @Test func aWholeReadThatBeganBeforeASyncAndFinishedLastLeavesTheLaterOneStanding() {
        var history = NonRenewingHistory()
        let earlier = history.partToRead
        history.noteSync()
        let later = history.partToRead

        history.finishRead(of: later)
        history.finishRead(of: earlier)

        #expect(history.partToRead == .subscriptions([]))
    }
}

extension NonRenewingHistory.Part {
    /// Whether the read reads the whole history.
    var isWhole: Bool {
        if case .whole = self { true } else { false }
    }
}
