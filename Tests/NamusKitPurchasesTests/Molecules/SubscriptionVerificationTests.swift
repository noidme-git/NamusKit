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

    /// Each pair of verifications, with the subscription it makes.
    static let cases: [
        (Verification<Purchase>, Verification<GroupSubscription.Renewal>, Verification<GroupSubscription>)
    ] = [
        (.verified(latest), .verified(renewal), .verified(subscription)),
        (.verified(latest), .unverified(renewal), .unverified(subscription)),
        (.unverified(latest), .verified(renewal), .unverified(subscription)),
        (.unverified(latest), .unverified(renewal), .unverified(subscription))
    ]

    @Test(arguments: cases)
    func aSubscriptionIsVerifiedOnlyWhenBothItsPartsAre(
        purchase: Verification<Purchase>,
        renewal: Verification<GroupSubscription.Renewal>,
        expected: Verification<GroupSubscription>
    ) {
        let subscription = Verification(state: .inGracePeriod, latestPurchase: purchase, renewal: renewal)

        #expect(subscription == expected)
    }
}
