import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitModeration
import Testing

/// What the person keeps to find again: saved listings, shown at once and sent through the outbox, and saved
/// searches; both kept on the device when the backend keeps none.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterSavedTests {
    /// A search for road bicycles, saved at the samples' moment.
    static let roadBicycles = SavedSearch(
        id: .sample("search-1"),
        name: "Road bicycles",
        query: ListingQuery(text: "road", categoryID: Samples.bicycles),
        creationDate: Samples.now
    )

    /// Bicycles for sale by ``Samples/seller``, `bike-1` and on.
    static func bicycles(_ count: Int) -> [Listing] {
        (1...count).map { number in
            var listing = Samples.bicycle()
            listing.id = .sample("bike-\(number)")
            return listing
        }
    }

    /// A fixture whose backend keeps no saved searches and can't be reached for anything else, as an adapter of a
    /// marketplace with no saved searches is while the device is offline.
    static func offlineWithNoSavedSearches() async -> CenterFixture {
        let fixture = CenterFixture()
        for kind in InMemoryListingService.Request.Kind.allCases {
            await fixture.service.setError(.networkUnavailable, for: kind)
        }
        for kind: InMemoryListingService.Request.Kind in [.savedSearches, .save, .deleteSearch, .markViewed] {
            await fixture.service.setError(.unsupported, for: kind)
        }
        return fixture
    }

    // MARK: Saved listings

    @Test("A save shows at once, dated now, while it's sent through the outbox; so does an unsave")
    func savedAtOnce() async throws {
        let bike = Samples.bicycle()
        let fixture = CenterFixture(account: Samples.buyer, listings: [bike])
        try await fixture.start()
        await fixture.service.hold(.setSaved)

        let save = try await fixture.center.setSaved(true, for: bike.id)
        let saved = [SavedListing(listingID: bike.id, savedDate: Samples.now)]
        #expect(await fixture.center.snapshot.savedListings == saved)
        #expect(await fixture.center.snapshot.write(for: .listing(bike.id))?.id == save)
        await fixture.service.release(.setSaved)
        #expect(await fixture.center.outcome(of: save) == .applied)
        #expect(await fixture.center.snapshot.savedListings == saved)
        #expect(await fixture.service.requests.contains(.setSaved(true, for: bike.id, key: save)))

        await fixture.service.hold(.setSaved)
        let unsave = try await fixture.center.setSaved(false, for: bike.id)
        #expect(await fixture.center.snapshot.savedListings.isEmpty)
        await fixture.service.release(.setSaved)
        #expect(await fixture.center.outcome(of: unsave) == .applied)
        #expect(await fixture.center.snapshot.savedListings.isEmpty)
        #expect(try await fixture.service.savedListings().isEmpty)
    }

    @Test("A save or an unsave the backend refuses goes back, with the date it was saved, and its change fails")
    func refusedGoesBack() async throws {
        let bikes = Self.bicycles(2)
        let earlier = SavedListing(listingID: bikes[1].id, savedDate: Samples.day(-2))
        let fixture = CenterFixture(account: Samples.buyer, listings: bikes, savedListings: [earlier])
        try await fixture.start()
        #expect(await fixture.center.snapshot.savedListings == [earlier])
        await fixture.service.setError(.notAllowed, for: .setSaved)

        let save = try await fixture.center.setSaved(true, for: bikes[0].id)
        #expect(await fixture.center.outcome(of: save) == .failed(.notAllowed))
        let unsave = try await fixture.center.setSaved(false, for: earlier.listingID)
        #expect(await fixture.center.outcome(of: unsave) == .failed(.notAllowed))

        let snapshot = await fixture.center.snapshot
        #expect(snapshot.savedListings == [earlier])
        #expect(snapshot.write(for: .listing(bikes[0].id))?.state == .failed(.notAllowed))
        #expect(snapshot.write(for: .listing(earlier.listingID))?.state == .failed(.notAllowed))
    }

    @Test("A refresh brings the backend's saved listings and its dates, and a save still on its way stays shown")
    func refreshKeepsSavesOnTheirWay() async throws {
        let bikes = Self.bicycles(2)
        let earlier = SavedListing(listingID: bikes[1].id, savedDate: Samples.day(-3))
        let fixture = CenterFixture(account: Samples.buyer, listings: bikes, savedListings: [earlier])
        try await fixture.start()
        await fixture.service.hold(.setSaved)
        let save = try await fixture.center.setSaved(true, for: bikes[0].id)
        let onItsWay = SavedListing(listingID: bikes[0].id, savedDate: Samples.now)

        await fixture.center.refresh([.savedListings])
        #expect(await fixture.center.snapshot.savedListings == [onItsWay, earlier])

        fixture.clock.advance(by: .seconds(60))
        await fixture.service.release(.setSaved)
        #expect(await fixture.center.outcome(of: save) == .applied)
        #expect(await fixture.center.snapshot.savedListings == [onItsWay, earlier])
        await fixture.center.refresh([.savedListings])
        let backendDated = SavedListing(listingID: bikes[0].id, savedDate: Samples.now.addingTimeInterval(60))
        #expect(await fixture.center.snapshot.savedListings == [backendDated, earlier])
    }

    @Test("With a backend that keeps no saved listings, the device keeps them, offline, through a relaunch")
    func savedListingsOnTheDevice() async throws {
        let bike = Samples.bicycle()
        let fixture = CenterFixture(account: Samples.buyer, listings: [bike])
        for kind in InMemoryListingService.Request.Kind.allCases {
            await fixture.service.setError(.networkUnavailable, for: kind)
        }
        await fixture.service.setError(.unsupported, for: .setSaved)
        await fixture.service.setError(.unsupported, for: .savedListings)
        try await fixture.start()

        let save = try await fixture.center.setSaved(true, for: bike.id)
        #expect(await fixture.center.outcome(of: save) == .applied)
        let saved = [SavedListing(listingID: bike.id, savedDate: Samples.now)]
        #expect(await fixture.center.refresh([.savedListings]).isEmpty)
        #expect(await fixture.center.snapshot.savedListings == saved)

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        await relaunched.refresh()
        #expect(await relaunched.snapshot.savedListings == saved)
        let unsave = try await relaunched.setSaved(false, for: bike.id)
        #expect(await relaunched.outcome(of: unsave) == .applied)
        #expect(await relaunched.snapshot.savedListings.isEmpty)
    }

    @Test("At most the policy's number of listings are saved, counting saves on their way; an unsave makes room")
    func savedListingLimit() async throws {
        let bikes = Self.bicycles(3)
        let fixture = CenterFixture(
            account: Samples.buyer, listings: bikes, policy: ListingCenter.Policy(maximumSavedListings: 2)
        )
        try await fixture.start()
        await fixture.service.hold(.setSaved)
        _ = try await fixture.center.setSaved(true, for: bikes[0].id)
        _ = try await fixture.center.setSaved(true, for: bikes[1].id)

        await #expect(throws: ListingsError.limitReached) {
            try await fixture.center.setSaved(true, for: bikes[2].id)
        }
        _ = try await fixture.center.setSaved(true, for: bikes[0].id)
        _ = try await fixture.center.setSaved(false, for: bikes[0].id)
        let third = try await fixture.center.setSaved(true, for: bikes[2].id)
        await fixture.service.release(.setSaved)
        #expect(await fixture.center.outcome(of: third) == .applied)
        #expect(Set(await fixture.center.snapshot.savedListings.map(\.listingID)) == [bikes[2].id, bikes[1].id])
    }

    @Test("A saved listing that has gone stays, shown as unavailable, until it's unsaved")
    func goneShowsUnavailable() async throws {
        let bikes = Self.bicycles(2)
        let fixture = CenterFixture(account: Samples.buyer, listings: bikes)
        try await fixture.start()
        for bike in bikes {
            let save = try await fixture.center.setSaved(true, for: bike.id)
            #expect(await fixture.center.outcome(of: save) == .applied)
            _ = try await fixture.center.listing(bike.id)
            #expect(await fixture.center.snapshot.isAvailable(bike.id, at: fixture.clock.date))
        }

        let removal = ModerationDecision(outcome: .removed, decisionDate: Samples.now)
        try await fixture.service.decide(ListingModeration(decision: removal), for: bikes[0].id)
        _ = try await fixture.center.listing(bikes[0].id)
        await fixture.service.setError(.notFound, for: .listing)
        await #expect(throws: ListingsError.notFound) { try await fixture.center.listing(bikes[1].id) }

        let snapshot = await fixture.center.snapshot
        #expect(snapshot.savedListings.count == 2)
        #expect(!snapshot.isAvailable(bikes[0].id, at: fixture.clock.date))
        #expect(!snapshot.isAvailable(bikes[1].id, at: fixture.clock.date))
        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(!(await relaunched.snapshot.isAvailable(bikes[1].id, at: fixture.clock.date)))

        let unsave = try await relaunched.setSaved(false, for: bikes[1].id)
        #expect(await relaunched.outcome(of: unsave) == .applied)
        #expect(await relaunched.snapshot.savedListings.map(\.listingID) == [bikes[0].id])
    }

    // MARK: Saved searches on the device

    @Test("With a backend that keeps no saved searches, one is saved, edited and removed on the device, offline")
    func searchesOnTheDevice() async throws {
        let fixture = await Self.offlineWithNoSavedSearches()
        try await fixture.start()

        let saved = try await fixture.center.saveSearch(Self.roadBicycles)
        #expect(await fixture.center.outcome(of: saved) == .applied)
        #expect(await fixture.center.snapshot.savedSearches == [Self.roadBicycles])

        var edited = Self.roadBicycles
        edited.name = "Road bicycles nearby"
        edited.alerts = .daily
        let edit = try await fixture.center.saveSearch(edited)
        #expect(await fixture.center.outcome(of: edit) == .applied)
        #expect(await fixture.center.snapshot.savedSearches == [edited])

        let removal = try await fixture.center.deleteSearch(edited.id)
        #expect(await fixture.center.outcome(of: removal) == .applied)
        #expect(await fixture.center.snapshot.savedSearches.isEmpty)
    }

    @Test("Saved searches kept on the device stay through a refresh and a relaunch, and a look at one is noted there")
    func searchesOnTheDeviceStay() async throws {
        let fixture = await Self.offlineWithNoSavedSearches()
        try await fixture.start()
        let saved = try await fixture.center.saveSearch(Self.roadBicycles)
        #expect(await fixture.center.outcome(of: saved) == .applied)

        let errors = await fixture.center.refresh([.savedSearches])
        #expect(errors.isEmpty)
        #expect(await fixture.center.snapshot.savedSearches == [Self.roadBicycles])

        fixture.clock.advance(by: .seconds(3_600))
        let look = try await fixture.center.markViewed(Self.roadBicycles.id)
        #expect(await fixture.center.outcome(of: look) == .applied)
        var viewed = Self.roadBicycles
        viewed.lastViewedDate = Samples.hour(1)
        #expect(await fixture.center.snapshot.savedSearches == [viewed])

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        await relaunched.refresh()
        #expect(await relaunched.snapshot.savedSearches == [viewed])
    }
}
