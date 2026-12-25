import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitModeration
import NamusKitNostr
import NamusKitPlaces
import NamusKitTesting
import Testing

/// What the service reads: listings found by category around a place, by price and in price order in the
/// marketplace's currency, and the app's moderators' labels as their decisions.
extension NostrListingServiceTests {
    @Test func aSearchFindsAListingInItsCategoryAroundItsPlace() async throws {
        let service = market.service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        let around = ListingQuery(categoryID: Samples.vehicles, area: .around(Samples.square, radius: .meters(2_000)))
        let elsewhere = ListingQuery(categoryID: Samples.vehicles, area: .around(
            try #require(Coordinate(latitude: 12.97, longitude: 77.59)), radius: .meters(2_000)
        ))

        #expect(try await service.search(around, page: nil).listings.map(\.id) == [id])
        #expect(try await service.search(elsewhere, page: nil).listings.isEmpty)
    }

    // MARK: Prices, in the marketplace's currency

    @Test func aSearchByPriceOrAmountFindsTheListingsWithinItAndMatchesTheRestOnTheDevice() async throws {
        let cheap = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        var dear = Samples.content()
        dear.title = "Mountain bicycle"
        dear.pricing = Listing.Pricing(amount: 900, currencyCode: "EUR")
        dear.attributes[Samples.deposit] = .money(200, currencyCode: "EUR")
        let theirs = try await market.service(signer: LocalSigner(Samples.buyer))
            .create(in: Samples.bicycles, dear, key: .sample("their-write"))
        let service = market.service()

        let underFiveHundred = try await service.search(
            ListingQuery(text: "Bicycle", categoryID: Samples.vehicles, price: .init(upper: 500)), page: nil
        )
        let withADeposit = try await service.search(
            ListingQuery(categoryID: Samples.vehicles, constraints: [Samples.deposit: .between(.init(lower: 100))]),
            page: nil
        )

        #expect(underFiveHundred.listings.map(\.id) == [cheap.id])
        #expect(withADeposit.listings.map(\.id) == [theirs.id])
    }

    @Test func aSearchInPriceOrderOrdersTheListingsByTheirPrices() async throws {
        let service = market.service()
        // Posted neither cheapest nor dearest first, so the newest first isn't an order of their prices.
        for (index, amount) in [Decimal(450), 120, 900].enumerated() {
            var content = Samples.content()
            content.pricing = Listing.Pricing(amount: amount, currencyCode: "EUR")
            _ = try await service.create(in: Samples.bicycles, content, key: .sample("write-\(index)"))
            market.advance(by: 1)
        }

        let cheapestFirst = try await service.search(ListingQuery(sort: .priceLowToHigh), page: nil)
        let dearestFirst = try await service.search(ListingQuery(sort: .priceHighToLow), page: nil)

        #expect(cheapestFirst.listings.compactMap(\.content.pricing?.amount) == [120, 450, 900])
        #expect(dearestFirst.listings.compactMap(\.content.pricing?.amount) == [900, 450, 120])
    }

    @Test func theModeratorsNewestLabelIsTheListingsDecision() async throws {
        let service = market.service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        let approval = ModerationDecision(outcome: .approved, decisionDate: Samples.now.addingTimeInterval(30))
        let removal = ModerationDecision(
            outcome: .removed,
            reasons: [.init(id: "prohibited", title: "Prohibited item")],
            decisionDate: Samples.now.addingTimeInterval(60)
        )
        let stranger = ModerationDecision(outcome: .reinstated, decisionDate: Samples.now.addingTimeInterval(120))
        let codec = market.codec
        let labels = [(approval, Samples.moderator), (removal, Samples.moderator), (stranger, Samples.buyer)]
        for (decision, key) in labels {
            let label = try codec.label(decision, for: id, by: key.publicKey).signed(with: key)
            try await market.keep(label, on: market.app)
        }

        let listing = try await service.listing(id)

        #expect(listing.state == .removed)
        #expect(listing.moderation?.decision.outcome == .removed)
        #expect(listing.moderation?.decision.reasons.map(\.id) == ["prohibited"])
        #expect(try await service.ownListings(page: nil).listings.map(\.state) == [.removed])
    }

    @Test func withoutTheModeratorsLabelsAListingShowsAsItsOwnerPublishedIt() async throws {
        let service = market.service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id

        let listing = try await service.listing(id)

        #expect(listing.state == .live)
        #expect(listing.moderation == nil)
    }
}
