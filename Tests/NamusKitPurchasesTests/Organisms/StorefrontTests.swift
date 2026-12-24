import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// The storefront, the country or region whose catalogue and prices the person sees, can change while the app runs;
/// products and prices loaded before then no longer hold.
@Suite("Storefront changes", .timeLimit(.minutes(1)))
struct StorefrontTests {
    let clock = ManualClock(startDate: Sample.start)
    static let unitedStates = MarketplaceStorefront(id: "143441", countryCode: "USA")
    static let india = MarketplaceStorefront(id: "143467", countryCode: "IND")

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date })
    }

    @Test func startingLearnsTheStorefront() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        await marketplace.setStorefront(Self.unitedStates)
        let center = makeCenter(marketplace)
        #expect(await center.storefront == nil)

        await center.start()

        #expect(await eventually { await center.storefront == Self.unitedStates })
    }

    @Test func aChangeOfStorefrontReachesEveryReader() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        await marketplace.setStorefront(Self.unitedStates)
        let center = makeCenter(marketplace)
        await center.start()
        #expect(await eventually { await center.storefront == Self.unitedStates })
        var first = await center.storefrontUpdates().makeAsyncIterator()
        var second = await center.storefrontUpdates().makeAsyncIterator()
        #expect(await first.next() == Self.unitedStates)
        #expect(await second.next() == Self.unitedStates)

        await marketplace.setStorefront(Self.india)

        #expect(await first.next() == Self.india)
        #expect(await second.next() == Self.india)
        #expect(await center.storefront == Self.india)
    }

    @Test func theSameStorefrontReportedAgainIsNoChange() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        await marketplace.setStorefront(Self.unitedStates)
        let center = makeCenter(marketplace)
        await center.start()
        #expect(await eventually { await center.storefront == Self.unitedStates })
        var changes = await center.storefrontUpdates().makeAsyncIterator()
        #expect(await changes.next() == Self.unitedStates)

        await marketplace.setStorefront(Self.unitedStates)
        await marketplace.setStorefront(Self.india)

        #expect(await changes.next() == Self.india)
    }

    @Test func aReaderBeforeTheStorefrontIsKnownHearsItFirst() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        var changes = await center.storefrontUpdates().makeAsyncIterator()

        await marketplace.setStorefront(Self.india)
        await center.start()

        #expect(await changes.next() == Self.india)
    }

    @Test func stoppingStopsListeningForTheStorefront() async {
        let marketplace = InMemoryMarketplace(now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()
        #expect(await marketplace.storefrontListenerCount == 1)

        await center.stop()

        #expect(await eventually { await marketplace.storefrontListenerCount == 0 })
        await center.start()
        #expect(await marketplace.storefrontListenerCount == 1)
    }

    @Test func aStorefrontChangeLeavesTheEntitlementsAsTheyAre() async {
        let owned = Sample.purchase(1)
        let marketplace = InMemoryMarketplace(entitlements: [.verified(owned)], now: { clock.date })
        await marketplace.setStorefront(Self.unitedStates)
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.setStorefront(Self.india)

        #expect(await eventually { await center.storefront == Self.india })
        #expect(await center.entitlements.contains(Sample.lifetime.id))
    }
}
