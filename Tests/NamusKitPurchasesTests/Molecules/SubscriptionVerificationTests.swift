import Foundation
import Testing
@testable import NamusKitPurchases

/// The marketplace signs a subscription's latest purchase and its renewal details each on its own, and either may have
/// been changed: the subscription counts as verified only when both verified.
@Suite("Subscription verification")
struct SubscriptionVerificationTests {
    static let latest = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start + 30 * 86_400)
    static let renewal = GroupSubscription.Renewal(willAutoRenew: true, nextProductID: Sample.yearly.id)
    static let subscription = GroupSubscription(state: .inGracePeriod, latestPurchase: latest, renewal: renewal)

    /// A pair of verifications, and the subscription they make.
    struct Case: Sendable {
        let purchase: Verification<Purchase>
        let renewal: Verification<GroupSubscription.Renewal>
        let expected: Verification<GroupSubscription>
    }

    static let cases = [
        Case(purchase: .verified(latest), renewal: .verified(renewal), expected: .verified(subscription)),
        Case(purchase: .verified(latest), renewal: .unverified(renewal), expected: .unverified(subscription)),
        Case(purchase: .unverified(latest), renewal: .verified(renewal), expected: .unverified(subscription)),
        Case(purchase: .unverified(latest), renewal: .unverified(renewal), expected: .unverified(subscription))
    ]

    @Test(arguments: cases)
    func aSubscriptionIsVerifiedOnlyWhenBothItsPartsAre(_ pair: Case) {
        let subscription = Verification(state: .inGracePeriod, latestPurchase: pair.purchase, renewal: pair.renewal)

        #expect(subscription == pair.expected)
    }
}
