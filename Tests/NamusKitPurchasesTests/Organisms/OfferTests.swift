import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitPurchases

/// Subscription offers: the introductory offer the marketplace applies by itself, promotional offers the app presents
/// with a signature from its server, win-back offers for people whose subscription lapsed, and offer codes.
@Suite("Subscription offers", .timeLimit(.minutes(1)))
struct OfferTests {
    let clock = ManualClock(startDate: Sample.start)
    let recorder = EventRecorder()

    static let loyal = SubscriptionOffer(
        id: "loyal",
        kind: .promotional,
        displayPrice: "$0.99",
        price: 0.99,
        period: BillingPeriod(1, .month),
        periodCount: 3,
        paymentMode: .payAsYouGo
    )

    static let comeBack = SubscriptionOffer(
        id: "come.back",
        kind: .winBack,
        displayPrice: "$0.00",
        price: 0,
        period: BillingPeriod(1, .month),
        periodCount: 1,
        paymentMode: .freeTrial
    )

    static let monthly = MarketplaceProduct(
        id: "pro.monthly",
        kind: .autoRenewableSubscription,
        displayName: "Pro monthly",
        displayPrice: "$2.99",
        price: 2.99,
        currencyCode: "USD",
        subscription: SubscriptionTerms(
            groupID: "pro",
            period: BillingPeriod(1, .month),
            promotionalOffers: [loyal],
            winBackOffers: [comeBack]
        )
    )

    func makeCenter(_ marketplace: InMemoryMarketplace) -> PurchaseCenter {
        PurchaseCenter(marketplace: marketplace, clock: clock, now: { clock.date }, handle: recorder.closure)
    }

    @Test func aPromotionalOfferGoesWithItsSignatureAndIsOnThePurchase() async {
        let marketplace = InMemoryMarketplace(products: [Self.monthly], now: { clock.date })
        let center = makeCenter(marketplace)
        let options = PurchaseOptions(offer: .promotional(id: "loyal", signature: "header.payload.signature"))

        let outcome = await center.purchase(Self.monthly, options: options)

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.offer == Purchase.Offer(kind: .promotional, id: "loyal"))
        #expect(await marketplace.purchaseRequests == [.init(productID: Self.monthly.id, options: options)])
    }

    @Test func aWinBackOfferIsBoughtLikeAnyOther() async {
        let marketplace = InMemoryMarketplace(products: [Self.monthly], now: { clock.date })
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Self.monthly, options: PurchaseOptions(offer: .winBack(id: "come.back")))

        guard case .purchased(let purchase) = outcome else {
            Issue.record("Expected a purchase, got \(outcome)")
            return
        }
        #expect(purchase.offer == Purchase.Offer(kind: .winBack, id: "come.back"))
        #expect(await center.entitlements.contains(Self.monthly.id))
    }

    @Test(arguments: [
        PurchaseOptions.Offer.promotional(id: "come.back", signature: "header.payload.signature"),
        .winBack(id: "loyal"),
        .winBack(id: "unknown")
    ])
    func anOfferTheProductDoesntListIsTurnedDownBeforeAsking(offer: PurchaseOptions.Offer) async {
        let marketplace = InMemoryMarketplace(products: [Self.monthly], now: { clock.date })
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Self.monthly, options: PurchaseOptions(offer: offer))

        #expect(outcome == .failed(.offerUnavailable))
        #expect(await marketplace.purchaseRequests.isEmpty)
    }

    @Test func anOfferOnAProductThatIsntASubscriptionIsTurnedDown() async {
        let marketplace = InMemoryMarketplace(products: Sample.all, now: { clock.date })
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Sample.lifetime, options: PurchaseOptions(offer: .winBack(id: "loyal")))

        #expect(outcome == .failed(.offerUnavailable))
    }

    @Test func theMarketplaceTurnsDownAnOfferItDoesntSell() async {
        let marketplace = InMemoryMarketplace(products: [Sample.monthly], now: { clock.date })
        let center = makeCenter(marketplace)

        let outcome = await center.purchase(Self.monthly, options: PurchaseOptions(offer: .winBack(id: "come.back")))

        #expect(outcome == .failed(.offerUnavailable))
        #expect(await marketplace.purchaseRequests.count == 1)
    }

    @Test func aWinBackOfferRedeemedInTheAppStoreArrivesAsAPurchase() async {
        let marketplace = InMemoryMarketplace(products: [Self.monthly], now: { clock.date })
        let center = makeCenter(marketplace)
        await center.start()

        await marketplace.send(.verified(Sample.purchase(
            5,
            of: Self.monthly,
            expiresAt: Sample.start + 30 * 86_400,
            offer: Purchase.Offer(kind: .winBack, id: "come.back")
        )))

        #expect(await eventually { await marketplace.finishedPurchaseIDs == [5] })
        #expect(await center.entitlements.contains(Self.monthly.id))
        #expect(recorder.delivered.first?.offer?.kind == .winBack)
    }

    @Test func theWinBackOffersAPersonCanTakeComeWithTheirSubscription() async throws {
        let lapsed = GroupSubscription(
            state: .expired,
            latestPurchase: Sample.purchase(1, of: Self.monthly, expiresAt: Sample.start),
            renewal: GroupSubscription.Renewal(
                willAutoRenew: false,
                expirationReason: .cancelled,
                eligibleWinBackOfferIDs: ["come.back"]
            )
        )
        let marketplace = InMemoryMarketplace(products: [Self.monthly], now: { clock.date })
        await marketplace.setSubscriptions([.verified(lapsed)], inGroup: "pro")
        let center = makeCenter(marketplace)

        let subscription = try await center.subscription(inGroup: "pro")

        #expect(subscription?.renewal?.eligibleWinBackOfferIDs == ["come.back"])
        #expect(GroupSubscription.Renewal(willAutoRenew: true).eligibleWinBackOfferIDs.isEmpty)
    }

    @Test func eachOfferSaysHowItReachesThePerson() {
        let terms = Self.monthly.subscription

        #expect(terms?.promotionalOffers.map(\.kind) == [.promotional])
        #expect(terms?.winBackOffers.map(\.kind) == [.winBack])
        #expect(SubscriptionTerms(groupID: "pro", period: BillingPeriod(1, .week)).promotionalOffers.isEmpty)
    }
}
