import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// Purchases shared through Family Sharing: each family member gets transactions of their own, which the App Store
/// revokes when the buyer stops sharing or leaves the family, and a person can hold their own purchase of a product
/// beside one shared with them.
@Suite("Family Sharing", .timeLimit(.minutes(1)))
struct FamilySharingTests {
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: recorder.closure)
    }

    @Test func aPurchaseSharedByFamilyArrivesAndEntitles() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(8, ownership: .familyShared)))

        #expect(await eventually { await center.entitlements.contains(Sample.lifetime.id) })
        #expect(await center.entitlements.purchase(for: Sample.lifetime.id)?.ownership == .familyShared)
    }

    @Test func sharingThatStopsEndsOnlyTheSharedPurchase() async {
        let own = Sample.purchase(1)
        let shared = Sample.purchase(8, purchasedAt: Sample.start + 60, ownership: .familyShared)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(own), .verified(shared)], now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(
            8,
            purchasedAt: Sample.start + 60,
            revokedAt: Sample.start + 120,
            ownership: .familyShared
        )))

        #expect(await eventually { recorder.revokedIDs == [8] })
        #expect(await center.entitlements.purchase(for: Sample.lifetime.id) == own)
        #expect(await marketplace.currentEntitlements() == [.verified(own)])
    }

    @Test func sharingThatStopsEndsTheEntitlementWhenThePersonHasNoneOfTheirOwn() async {
        let shared = Sample.purchase(8, ownership: .familyShared)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(shared)], now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(8, revokedAt: Sample.start + 60, ownership: .familyShared)))

        #expect(await eventually { await center.entitlements.isEmpty })
    }

    @Test func thePersonsOwnPurchaseIsChosenOverAnEqualSharedOne() {
        let own = Sample.purchase(1)
        let shared = Sample.purchase(8, purchasedAt: Sample.start + 60, ownership: .familyShared)

        #expect(Entitlements(purchases: [own, shared]).purchase(for: Sample.lifetime.id) == own)
        #expect(Entitlements(purchases: [shared, own]).purchase(for: Sample.lifetime.id) == own)
    }

    @Test func aSharedSubscriptionThatLastsLongerIsChosenOverTheirOwn() {
        let own = Sample.purchase(1, of: Sample.monthly, expiresAt: Sample.start + 86_400)
        let shared = Sample.purchase(
            8,
            of: Sample.monthly,
            expiresAt: Sample.start + 10 * 86_400,
            ownership: .familyShared
        )

        #expect(Entitlements(purchases: [own, shared]).purchase(for: Sample.monthly.id) == shared)
    }
}
