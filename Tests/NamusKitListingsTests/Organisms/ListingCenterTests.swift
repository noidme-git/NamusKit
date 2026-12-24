import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// A centre for tests: an in-memory service and store, on a manual clock whose date starts at ``Samples/now``, with
/// a catalogue of sports and, under it, bicycles with ``BicycleSchema/schema``.
struct CenterFixture {
    static let sports = ListingCategory(id: .sample("sports"), title: "Sports")
    static let bicycles = ListingCategory(
        id: Samples.bicycles, parentID: sports.id, title: "Bicycles", schema: BicycleSchema.schema
    )

    /// A road bicycle's content with no problems, whose photo is uploaded already.
    static let content: ListingContent = {
        var content = BicycleSchema.valid
        content.photos = [Listing.Photo(id: .sample("photo-1"), url: URL(string: "https://photos.example/1.jpg"))]
        return content
    }()

    let account: PersonID
    let clock: ManualClock
    let store: FaultInjectingFileStore
    let service: InMemoryListingService
    /// The service as the centre reaches it when its reads land late; the centre goes to ``service`` straight
    /// otherwise.
    let late: LateReads
    let center: ListingCenter
    /// Makes a centre over the fixture's service, store, policy, clock and log.
    private let makeCenter: @Sendable () -> ListingCenter

    /// A fixture whose service holds `listings`, `offers`, `savedSearches`, `savedListings`, `packages` and
    /// `loadedOptions`, for `account`, whose centre writes to `log`, and reaches the service through ``late`` when
    /// `readsLate`.
    init(
        account: PersonID = Samples.seller,
        listings: [Listing] = [],
        offers: [ListingOffer] = [],
        savedSearches: [SavedSearch] = [],
        savedListings: [SavedListing] = [],
        packages: [ListingPackage] = [],
        loadedOptions: [ListingAttribute.Key: [ListingAttribute.Option]] = [:],
        policy: ListingCenter.Policy = .standard,
        store: FaultInjectingFileStore = FaultInjectingFileStore(),
        readsLate: Bool = false,
        log: Log = .disabled
    ) {
        let clock = ManualClock(startDate: Samples.now)
        self.account = account
        self.clock = clock
        self.store = store
        let service = InMemoryListingService(
            account: account,
            categories: [Self.sports, Self.bicycles],
            listings: listings,
            offers: offers,
            savedSearches: savedSearches,
            savedListings: savedListings,
            packages: packages,
            loadedOptions: loadedOptions,
            now: { clock.date }
        )
        self.service = service
        let late = LateReads(service)
        self.late = late
        let backend: any ListingService = readsLate ? late : service
        let makeCenter: @Sendable () -> ListingCenter = {
            ListingCenter(
                service: backend,
                account: account,
                store: store,
                locale: Locale(identifier: "en_US_POSIX"),
                timeZone: .gmt,
                policy: policy,
                clock: clock,
                now: { clock.date },
                log: log
            )
        }
        self.makeCenter = makeCenter
        center = makeCenter()
    }

    /// Another centre over the same service, store, policy, clock and log, as after a relaunch.
    func relaunched() -> ListingCenter {
        makeCenter()
    }

    /// Starts the centre and reads every part from the service.
    func start() async throws {
        try await center.start()
        await center.refresh()
    }

    /// A draft of a new bicycle with `content`, kept by the centre.
    func draft(_ content: ListingContent = Self.content) async throws -> ListingDraft {
        var draft = await center.makeDraft(in: Samples.bicycles)
        draft.content = content
        try await center.saveDraft(draft)
        return try #require(await center.snapshot.drafts.first { $0.id == draft.id })
    }
}

/// Drafts and submitting them, and refreshing the snapshot's parts.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterTests {
    // MARK: Submitting

    @Test("A draft with problems isn't sent: submit throws its problems and queues nothing")
    func submitWithProblems() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        var content = CenterFixture.content
        content.title = "Bike"
        let draft = try await fixture.draft(content)
        await #expect(throws: ListingsError.invalid([ListingProblem(.title, .tooShort(minimum: 5))])) {
            try await fixture.center.submit(draft.id)
        }
        #expect(await fixture.center.snapshot.writes.isEmpty)
        #expect(await fixture.service.requests.contains { $0.kind == .create } == false)
    }

    @Test("A draft with no category, or one the catalogue doesn't hold, has that problem alone")
    func problemsOfCategory() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = await fixture.center.makeDraft()
        #expect(await fixture.center.problems(in: draft) == [ListingProblem(.category, .missing)])
        var parent = draft
        parent.categoryID = CenterFixture.sports.id
        #expect(await fixture.center.problems(in: parent) == [ListingProblem(.category, .notAnOption)])
    }

    @Test("A submitted draft is applied: the listing appears, the draft goes, and the outcome is applied")
    func submitApplied() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await fixture.draft()
        let write = try await fixture.center.submit(draft.id)
        #expect(await fixture.center.snapshot.write(for: .draft(draft.id))?.id == write)

        #expect(await fixture.center.outcome(of: write) == .applied)
        let snapshot = await fixture.center.snapshot
        let listing = try #require(snapshot.ownListings.first)
        #expect(listing.state == .live)
        #expect(listing.content == CenterFixture.content)
        #expect(snapshot.drafts.isEmpty)
        #expect(snapshot.writes.isEmpty)
        #expect(await fixture.service.requests.filter { $0.kind == .create } == [
            .create(in: Samples.bicycles, key: write)
        ])
    }

    @Test("A draft being sent can't be changed or sent again")
    func draftBeingSent() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        await fixture.service.hold(.create)
        let draft = try await fixture.draft()
        _ = try await fixture.center.submit(draft.id)
        await #expect(throws: ListingsError.duplicate) { try await fixture.center.submit(draft.id) }
        await #expect(throws: ListingsError.notAllowed) { try await fixture.center.saveDraft(draft) }
        await fixture.service.release(.create)
    }

    // MARK: Drafts

    @Test("An edit starts from the listing, and sends its content against the revision it began from")
    func editDraft() async throws {
        var listing = Samples.bicycle()
        listing.content = CenterFixture.content
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()
        let kept = try #require(await fixture.center.snapshot.ownListings.first)
        var draft = try await fixture.center.makeDraft(editing: listing.id)
        #expect(draft.listingID == listing.id)
        #expect(draft.content == listing.content)
        #expect(try await fixture.center.makeDraft(editing: listing.id) == draft)

        draft.content.title = "Road bicycle, serviced"
        try await fixture.center.saveDraft(draft)
        let write = try await fixture.center.submit(draft.id)
        #expect(await fixture.center.outcome(of: write) == .applied)
        #expect(await fixture.service.requests.contains(.update(listing.id, baseRevision: kept.revision, key: write)))
        #expect(await fixture.center.snapshot.ownListings.first?.content.title == "Road bicycle, serviced")
        #expect(await fixture.center.snapshot.drafts.isEmpty)
    }

    @Test("Someone else's listing can't be edited")
    func editOthersListing() async throws {
        let fixture = CenterFixture(account: Samples.buyer, listings: [Samples.bicycle()])
        try await fixture.start()
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.center.makeDraft(editing: Samples.bicycle().id)
        }
    }

    // MARK: Refreshing

    @Test("Each part that comes back is kept and dated; one that fails keeps its copy and reports its error")
    func refreshPerPart() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        let first = await fixture.center.snapshot
        #expect(first.categories?.categories.map(\.id) == [CenterFixture.sports.id, Samples.bicycles])
        #expect(first.ownListings.map(\.id) == [Samples.bicycle().id])
        #expect(first.refreshDates[.ownListings] == Samples.now)

        await fixture.service.setError(.serverUnavailable, for: .ownListings)
        fixture.clock.advance(by: .seconds(60))
        let errors = await fixture.center.refresh()
        #expect(errors == [.ownListings: .serverUnavailable])
        let second = await fixture.center.snapshot
        #expect(second.ownListings == first.ownListings)
        #expect(second.refreshDates[.ownListings] == Samples.now)
        #expect(second.refreshDates[.categories] == Samples.now.addingTimeInterval(60))
    }

    @Test("A part the backend doesn't have is empty, with no error")
    func refreshUnsupported() async throws {
        let fixture = CenterFixture()
        await fixture.service.setError(.unsupported, for: .packages)
        try await fixture.center.start()
        let errors = await fixture.center.refresh([.packages, .categories])
        #expect(errors.isEmpty)
        #expect(await fixture.center.snapshot.packages.isEmpty)
        #expect(await fixture.center.snapshot.refreshDates[.packages] == Samples.now)
    }

    @Test("A listing read is kept among those viewed lately, up to the policy's limit, the latest first")
    func viewedListings() async throws {
        let others = (1...3).map { number in
            var listing = Samples.bicycle()
            listing.id = .sample("bike-\(number)")
            return listing
        }
        let fixture = CenterFixture(
            account: Samples.buyer, listings: others, policy: ListingCenter.Policy(cachedListingLimit: 2)
        )
        try await fixture.start()
        for listing in others {
            _ = try await fixture.center.listing(listing.id)
        }
        #expect(await fixture.center.snapshot.viewedListings.map(\.id) == [others[2].id, others[1].id])
    }
}
