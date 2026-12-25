import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitPlaces
import Testing

/// What the area refuses, said as a marketplace would, and the parts of a marketplace that area posts don't have.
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
        (.copiesPending, .serverUnavailable),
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

    @Test("Options, packages, allowances, offers, reports, saved searches and photos aren't the area's")
    func unsupportedParts() async throws {
        let service = AreaListingFixture().service
        let key = ListingWrite.ID.sample("write-1")
        let photo = Listing.Photo(id: .sample("photo-1"), url: URL(string: "https://photos.example/1.jpg"))
        let search = SavedSearch(
            id: .sample("search-1"),
            name: "Bicycles",
            query: ListingQuery(),
            creationDate: Samples.now
        )
        let order = PackageOrder(packageID: .sample("pack-1"), paymentProof: "proof", key: key)

        await #expect(throws: ListingsError.unsupported) {
            try await service.options(for: Samples.frameSize, in: Samples.bicycles, given: [:])
        }
        await #expect(throws: ListingsError.unsupported) { try await service.packages() }
        await #expect(throws: ListingsError.unsupported) { try await service.allowances() }
        await #expect(throws: ListingsError.unsupported) { try await service.redeem(order) }
        await #expect(throws: ListingsError.unsupported) { try await service.offers(page: nil) }
        await #expect(throws: ListingsError.unsupported) {
            try await service.send(.respond(.sample("offer-1"), .accept), key: key)
        }
        await #expect(throws: ListingsError.unsupported) {
            try await service.report(ListingReport(listingID: .sample("address-1"), reasonID: "spam"), key: key)
        }
        await #expect(throws: ListingsError.unsupported) { try await service.savedSearches() }
        await #expect(throws: ListingsError.unsupported) { try await service.save(search, key: key) }
        await #expect(throws: ListingsError.unsupported) { try await service.deleteSearch(search.id, key: key) }
        await #expect(throws: ListingsError.unsupported) {
            try await service.markViewed(search.id, at: Samples.now, key: key)
        }
        let upload = Listing.Photo.Upload(id: photo.id, data: Data([1]), contentType: "image/jpeg")
        await #expect(throws: ListingsError.unsupported) { try await service.upload(upload, key: key) }
        await #expect(throws: ListingsError.unsupported) { try await service.deletePhoto(photo, key: key) }
    }
}
