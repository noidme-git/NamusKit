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
