import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitTesting
import Testing

/// What the service reads: listings found by category around a place, and the app's moderators' labels as their
/// decisions.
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
        #expect(listing.moderation?.outcome == .removed)
        #expect(listing.moderation?.reasons.map(\.id) == ["prohibited"])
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
