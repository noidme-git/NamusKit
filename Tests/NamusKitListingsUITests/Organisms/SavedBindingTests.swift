import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import Testing

/// A product card's heart, bound to the centre's saved listings: it shows the set, a tap saves or unsaves through
/// the centre at once, and a change the backend refuses, or the person's limit, puts the heart back and says so once.
/// It drives a started centre over the in-memory service, so it sits with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SavedBindingTests {
    static let bicycle = Listing.ID.sample("bike-1")
    static let tandem = Listing.ID.sample("bike-2")

    let service: InMemoryListingService
    let center: ListingCenter
    let model: SavedListingsModel

    init() async throws {
        try await self.init(policy: .standard)
    }

    /// The listings whose hearts the tests change, as the backend holds them: the bicycle and a tandem like it.
    static let listings: [Listing] = {
        var tandem = Samples.bicycle()
        tandem.id = Self.tandem
        return [Samples.bicycle(), tandem]
    }()

    /// A model over a started centre with `policy`, whose backend holds ``listings``, and `saved` saved already.
    init(policy: ListingCenter.Policy, saved: [SavedListing] = [], log: Log = .disabled) async throws {
        let clock = ManualClock(startDate: Samples.now)
        service = InMemoryListingService(
            account: Samples.buyer, listings: Self.listings, savedListings: saved, now: { clock.date }
        )
        center = ListingCenter(
            service: service,
            account: Samples.buyer,
            store: InMemoryFileStore(),
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: .gmt,
            policy: policy,
            clock: clock,
            now: { clock.date }
        )
        try await center.start()
        await center.refresh([.savedListings])
        model = SavedListingsModel(center: center, log: log)
    }

    /// Whether the centre's snapshot holds `id` among the saved listings.
    func centreSaved(_ id: Listing.ID) async -> Bool {
        await center.snapshot.savedListings.contains { $0.listingID == id }
    }

    @Test("The heart shows what the backend held saved")
    func showsSaved() async throws {
        let suite = try await SavedBindingTests(
            policy: .standard, saved: [SavedListing(listingID: Self.bicycle, savedDate: Samples.day(-1))]
        )
        #expect(await eventually { suite.model.isSaved(Self.bicycle).wrappedValue })
        #expect(suite.model.isSaved(Self.tandem).wrappedValue == false)
    }

    @Test("A tap fills the heart at once and saves through the centre; another empties it and unsaves")
    func tap() async {
        let heart = model.isSaved(Self.bicycle)
        heart.wrappedValue = true
        #expect(heart.wrappedValue)
        #expect(await eventually { await centreSaved(Self.bicycle) })
        #expect(await eventually { await service.requests.contains { $0.kind == .setSaved } })

        heart.wrappedValue = false
        #expect(heart.wrappedValue == false)
        #expect(await eventually { await !centreSaved(Self.bicycle) })
        #expect(heart.wrappedValue == false)
        #expect(await eventually { await center.snapshot.writes.allSatisfy { $0.state == .applied } })
        #expect(model.failure == nil)
    }

    @Test("A save made elsewhere shows on the heart")
    func savedElsewhere() async throws {
        _ = try await center.setSaved(true, for: Self.tandem)
        #expect(await eventually { model.isSaved(Self.tandem).wrappedValue })
    }

    @Test("A save the backend refuses puts the heart back and says so once")
    func refused() async throws {
        await service.setError(.notAllowed, for: .setSaved)
        let heart = model.isSaved(Self.bicycle)
        heart.wrappedValue = true
        #expect(heart.wrappedValue)

        #expect(await eventually { model.failure != nil })
        let failure = try #require(model.failure)
        #expect(failure.listingID == Self.bicycle)
        #expect(ListingWordsTests.english(failure.message) == "Couldn't save the listing")
        #expect(await eventually { heart.wrappedValue == false })

        // Once seen, it isn't said again: the next failure is the next listing's.
        model.failure = nil
        model.isSaved(Self.tandem).wrappedValue = true
        #expect(await eventually { model.failure != nil })
        #expect(model.failure?.listingID == Self.tandem)
        #expect(model.failure?.id != failure.id)
    }

    @Test("An unsave the backend refuses fills the heart again and says so")
    func unsaveRefused() async throws {
        let suite = try await SavedBindingTests(
            policy: .standard, saved: [SavedListing(listingID: Self.bicycle, savedDate: Samples.day(-1))]
        )
        let heart = suite.model.isSaved(Self.bicycle)
        #expect(await eventually { heart.wrappedValue })
        await suite.service.setError(.notAllowed, for: .setSaved)
        heart.wrappedValue = false
        #expect(heart.wrappedValue == false)

        #expect(await eventually { suite.model.failure != nil })
        let failure = try #require(suite.model.failure)
        #expect(ListingWordsTests.english(failure.message) == "Couldn't remove the listing from saved")
        #expect(await eventually { heart.wrappedValue })
    }

    @Test("Over the limit, the heart stays empty and says the saved listings are full")
    func limit() async throws {
        let suite = try await SavedBindingTests(
            policy: ListingCenter.Policy(maximumSavedListings: 1),
            saved: [SavedListing(listingID: Self.bicycle, savedDate: Samples.day(-1))]
        )
        #expect(await eventually { suite.model.isSaved(Self.bicycle).wrappedValue })
        let heart = suite.model.isSaved(Self.tandem)
        heart.wrappedValue = true

        #expect(await eventually { suite.model.failure != nil })
        let failure = try #require(suite.model.failure)
        #expect(failure.listingID == Self.tandem)
        #expect(ListingWordsTests.english(failure.message) == "Your saved listings are full")
        #expect(heart.wrappedValue == false)
        #expect(await suite.centreSaved(Self.tandem) == false)
    }
}
