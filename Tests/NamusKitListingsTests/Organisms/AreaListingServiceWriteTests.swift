import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitPlaces
import Testing

/// Posting and editing a listing as a replaceable area post, at an address made from the change that created it;
/// saving listings through the sync the app gives; and a data wipe, which removes the journal.
@Suite(.timeLimit(.minutes(1)))
struct AreaListingServiceWriteTests {
    /// The drafts the area was asked to publish, in order, with their write keys.
    static func publications(
        of area: InMemoryAreaPostService<Listing>
    ) async -> [(draft: AreaPost<Listing>.Draft, key: AreaPost<Listing>.WriteKey)] {
        await area.requests.compactMap { request in
            guard case .publish(let draft, let key) = request else { return nil }
            return (draft, key)
        }
    }

    @Test("A new listing is a replaceable post at its change's key, filed at its place, live for 30 days")
    func createPostsReplaceableWithLifetime() async throws {
        let fixture = AreaListingFixture()

        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(price: 450),
            key: .sample("write-1")
        )

        let published = try #require(await Self.publications(of: fixture.area).first)
        // SHA-256 of "write-1", its first 16 bytes in base32, lower case and unpadded, as Python's base64 writes it.
        #expect(published.draft.persistence == .replaceable(.sample("7xyizevta3qdjxnh7kx723iacm")))
        #expect(published.key.rawValue == "write-1")
        #expect(published.draft.scope == AreaScope(AreaListingFixture.town, lengths: 3...6))
        #expect(published.draft.topics == ["bicycles"])
        #expect(published.draft.labels == ["price:EUR:200"])
        #expect(published.draft.expirationDate == Samples.day(30))
        #expect(listing.state == .live)
        #expect(listing.owner == Samples.seller)
        #expect(listing.postedDate == Samples.now)
        #expect(listing.expirationDate == Samples.day(30))
        #expect(await fixture.area.posts.compactMap(\.address).map(\.rawValue) == [listing.id.rawValue])
    }

    @Test("Only the centre of the place's length-6 cell leaves the device; the owner's own listing keeps the place")
    func publishedPlaceIsItsCellCentre() async throws {
        let fixture = AreaListingFixture()
        let place = AreaListingFixture.town
        let cell = Geohash(place, length: 6)

        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(at: place),
            key: .sample("write-1")
        )

        let published = try #require(await Self.publications(of: fixture.area).first)
        #expect(cell.center != place)
        #expect(published.draft.body.content.locality?.coordinate == cell.center)
        #expect(listing.content.locality?.coordinate == place)
        let own = try await fixture.relaunched().ownListings(page: nil)
        #expect(own.listings.map(\.content.locality?.coordinate) == [place])
    }

    @Test("A create sent again, even after a relaunch, has the same address")
    func retryKeepsAddress() async throws {
        let fixture = AreaListingFixture()
        let content = AreaListingFixture.content()

        let bicycles = AreaListingFixture.bicycles.id
        let first = try await fixture.service.create(in: bicycles, content, key: .sample("write-1"))
        let again = try await fixture.relaunched().create(in: bicycles, content, key: .sample("write-1"))
        let other = try await fixture.service.create(in: bicycles, content, key: .sample("write-2"))

        #expect(again.id == first.id)
        #expect(other.id != first.id)
        let keys = await Self.publications(of: fixture.area).map(\.draft.persistence)
        #expect(keys == [
            .replaceable(.sample("7xyizevta3qdjxnh7kx723iacm")),
            .replaceable(.sample("7xyizevta3qdjxnh7kx723iacm")),
            .replaceable(.sample("dv5jmqje6l5g4xhvgx3brgc724"))
        ])
    }

    @Test("A listing the area holds for review is in review")
    func heldIsInReview() async throws {
        let fixture = AreaListingFixture()
        await fixture.area.setHoldsForReview(true)

        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )

        #expect(listing.state == .inReview)
        #expect(await fixture.area.posts.isEmpty)
    }

    @Test("An edit replaces the post at its address, and keeps the date first posted and the expiry")
    func editKeepsPublishedDateAndExpiry() async throws {
        let fixture = AreaListingFixture()
        let created = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(title: "Road bicycle"),
            key: .sample("write-1")
        )
        fixture.clock.advance(by: .seconds(2 * 86_400))

        let edited = try await fixture.service.update(
            created.id,
            in: AreaListingFixture.bicycles.id,
            to: AreaListingFixture.content(title: "Road bicycle, new tyres", price: 550),
            baseRevision: created.revision,
            key: .sample("write-2")
        )

        #expect(edited.id == created.id)
        #expect(edited.state == .live)
        #expect(edited.content.title == "Road bicycle, new tyres")
        #expect(edited.postedDate == Samples.now)
        #expect(edited.modificationDate == Samples.day(2))
        #expect(edited.expirationDate == Samples.day(30))
        #expect(edited.revision != created.revision)
        let published = await Self.publications(of: fixture.area).map(\.draft)
        #expect(published.map(\.persistence) == [
            .replaceable(.sample("7xyizevta3qdjxnh7kx723iacm")),
            .replaceable(.sample("7xyizevta3qdjxnh7kx723iacm"))
        ])
        #expect(published.last?.labels == ["price:EUR:500"])
        #expect(await fixture.area.posts.map(\.body.content.title) == ["Road bicycle, new tyres"])
    }

    @Test("A listing posted elsewhere is edited at its own key, read from the area")
    func editOfAListingPostedElsewhere() async throws {
        var elsewhere = AreaListingFixture.post(1, by: Samples.seller)
        elsewhere.body.id = .sample("key-from-another-device")
        let fixture = AreaListingFixture(posts: [elsewhere])

        let edited = try await fixture.service.update(
            .sample("other-address-1"),
            in: AreaListingFixture.bicycles.id,
            to: AreaListingFixture.content(title: "Road bicycle, new tyres"),
            baseRevision: nil,
            key: .sample("write-2")
        )

        #expect(edited.content.title == "Road bicycle, new tyres")
        let published = try #require(await Self.publications(of: fixture.area).first)
        #expect(published.draft.persistence == .replaceable(.sample("key-from-another-device")))
    }

    @Test("Someone else's listing can't be edited, and one that isn't there isn't found")
    func editRefusals() async throws {
        let fixture = AreaListingFixture(posts: [AreaListingFixture.post(1)])

        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.service.update(
                .sample("other-address-1"),
                in: AreaListingFixture.bicycles.id,
                to: AreaListingFixture.content(),
                baseRevision: nil,
                key: .sample("write-1")
            )
        }
        await #expect(throws: ListingsError.notFound) {
            try await fixture.service.update(
                .sample("nowhere"),
                in: AreaListingFixture.bicycles.id,
                to: AreaListingFixture.content(),
                baseRevision: nil,
                key: .sample("write-2")
            )
        }
        #expect(await Self.publications(of: fixture.area).isEmpty)
    }

    @Test("A listing needs a category of the catalogue and a place, or nothing is posted")
    func createNeedsCategoryAndPlace() async throws {
        let fixture = AreaListingFixture()
        var placeless = AreaListingFixture.content()
        placeless.locality?.coordinate = nil

        await #expect(throws: ListingsError.invalid([ListingProblem(.category, .notAnOption)])) {
            let content = AreaListingFixture.content()
            return try await fixture.service.create(in: .sample("boats"), content, key: .sample("write-1"))
        }
        await #expect(throws: ListingsError.invalid([ListingProblem(.locality, .missing)])) {
            try await fixture.service.create(in: AreaListingFixture.bicycles.id, placeless, key: .sample("write-2"))
        }
        #expect(await Self.publications(of: fixture.area).isEmpty)
    }

    // MARK: Saved listings

    @Test("Saved listings go through the sync it's given, and with none they're the device's to keep")
    func savedListingsThroughSync() async throws {
        let sync = SavedListingsInMemory { Samples.now }
        let service = AreaListingFixture(savedListings: sync).service

        try await service.setSaved(true, for: .sample("address-1"), key: .sample("write-1"))
        try await service.setSaved(true, for: .sample("address-2"), key: .sample("write-2"))
        try await service.setSaved(false, for: .sample("address-1"), key: .sample("write-3"))

        #expect(try await service.savedListings() == [
            SavedListing(listingID: .sample("address-2"), savedDate: Samples.now)
        ])
        await sync.setError(.limitReached)
        await #expect(throws: ListingsError.limitReached) {
            try await service.setSaved(true, for: .sample("address-3"), key: .sample("write-4"))
        }

        let unsynced = AreaListingFixture().service
        await #expect(throws: ListingsError.unsupported) { try await unsynced.savedListings() }
        await #expect(throws: ListingsError.unsupported) {
            try await unsynced.setSaved(true, for: .sample("address-1"), key: .sample("write-1"))
        }
    }

    // MARK: The wipe

    @Test("A data wipe removes the journal, so the listings only it kept are gone, after a relaunch too")
    func wipe() async throws {
        let fixture = AreaListingFixture()
        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        fixture.clock.advance(by: .seconds(60))
        _ = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        #expect(try await fixture.service.ownListings(page: nil).listings.map(\.state) == [.paused])

        var registry = Registry()
        fixture.service.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(report.isComplete)
        #expect(steps.map(\.id) == ["listings.area:area-listings"])
        #expect(steps.map(\.phase) == [.erase])
        #expect(try fixture.store.contentsOfDirectory(at: "").isEmpty)
        #expect(try await fixture.service.ownListings(page: nil).listings.isEmpty)
        #expect(try await fixture.relaunched().ownListings(page: nil).listings.isEmpty)
    }

    @Test("A change the area answers after a wipe keeps nothing on the device")
    func changeAnsweredAfterWipeKeepsNothing() async throws {
        let fixture = AreaListingFixture()
        let listing = try await fixture.service.create(
            in: AreaListingFixture.bicycles.id,
            AreaListingFixture.content(),
            key: .sample("write-1")
        )
        fixture.clock.advance(by: .seconds(60))
        await fixture.area.hold(.withdraw)

        async let paused = fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        #expect(await eventually { await fixture.area.requests.contains { $0.kind == .withdraw } })
        try await fixture.service.removeAll()
        await fixture.area.release(.withdraw)

        #expect(try await paused.state == .paused)
        #expect(try await fixture.service.ownListings(page: nil).listings.isEmpty)
    }
}
