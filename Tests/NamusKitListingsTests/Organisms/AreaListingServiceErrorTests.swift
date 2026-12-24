import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitPlaces
import Testing

/// What the area refuses, said as a marketplace would.
@Suite(.timeLimit(.minutes(1)))
struct AreaListingServiceErrorTests {
    /// Each failure of the area, and the marketplace's error for it.
    static let mappings: [(AreaPostError, ListingsError)] = [
        (.invalid(field: "category"), .invalid([ListingProblem(.category, .rejected(code: "invalid", message: nil))])),
        (.invalid(field: "title"), .invalid([ListingProblem(.title, .rejected(code: "invalid", message: nil))])),
        (.invalid(field: "details"), .invalid([ListingProblem(.details, .rejected(code: "invalid", message: nil))])),
        (.invalid(field: "price"), .invalid([ListingProblem(.price, .rejected(code: "invalid", message: nil))])),
        (.invalid(field: "photos"), .invalid([ListingProblem(.photos, .rejected(code: "invalid", message: nil))])),
        (.invalid(field: "locality"), .invalid([ListingProblem(.locality, .rejected(code: "invalid", message: nil))])),
        (.invalid(field: "g"), .invalid([])),
        (.invalid(field: nil), .invalid([])),
        (.refused, .notAllowed),
        (.limitReached, .limitReached),
        (.rateLimited(retryAfter: .seconds(30)), .rateLimited(retryAfter: .seconds(30))),
        (.rateLimited(retryAfter: nil), .rateLimited(retryAfter: nil)),
        (.unauthorized, .unauthorized),
        (.unavailable, .networkUnavailable),
        (.tooLarge, .invalid([ListingProblem(.photos, .rejected(code: "too-large", message: nil))])),
        (.malformed, .malformed),
        (.unsupported, .unexpected)
    ]

    @Test("The area's failures are the marketplace's, whether it's read or written", arguments: mappings)
    func errorMapping(_ failure: AreaPostError, _ expected: ListingsError) async throws {
        let fixture = AreaListingFixture()
        await fixture.area.setError(failure, for: .publish)
        await fixture.area.setError(failure, for: .page)

        await #expect(throws: expected) {
            try await fixture.service.create(
                in: AreaListingFixture.bicycles.id,
                AreaListingFixture.content(),
                key: .sample("write-1")
            )
        }
        await #expect(throws: expected) {
            try await fixture.service.search(ListingQuery(), page: nil)
        }
    }

    @Test("A change the area couldn't take keeps nothing, so the same change sent again posts once")
    func failedChangeKeepsNothing() async throws {
        let fixture = AreaListingFixture()
        await fixture.area.setError(.unavailable, for: .publish)
        let bicycles = AreaListingFixture.bicycles.id

        await #expect(throws: ListingsError.networkUnavailable) {
            try await fixture.service.create(in: bicycles, AreaListingFixture.content(), key: .sample("write-1"))
        }
        #expect(try await fixture.service.ownListings(page: nil).listings.isEmpty)

        await fixture.area.setError(nil, for: .publish)
        let created = try await fixture.service.create(
            in: bicycles,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        #expect(try await fixture.service.ownListings(page: nil).listings.map(\.id) == [created.id])
    }
}
