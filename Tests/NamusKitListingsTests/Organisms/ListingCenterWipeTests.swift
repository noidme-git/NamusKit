import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// The stream of the snapshot's changes, and a data wipe: everything the centre holds goes, its files and the changes
/// on their way among them, and nothing that arrives after the wipe from before it is kept.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterWipeTests {
    // MARK: The stream of changes

    @Test("A stream starts with the snapshot now, then each change, never the same snapshot twice in a row")
    func streamOfChanges() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        var snapshots = fixture.center.snapshots().makeAsyncIterator()
        let first = try #require(await snapshots.next())
        #expect(first == (await fixture.center.snapshot))
        #expect(first.ownListings == [Samples.bicycle()])

        await fixture.center.stop()
        try await fixture.center.start()
        let draft = await fixture.center.makeDraft(in: Samples.bicycles)
        let second = try #require(await snapshots.next())
        #expect(second.drafts == [draft])

        try await fixture.center.removeAll()
        #expect(await snapshots.next() == .empty)
    }

    // MARK: Erasing

    @Test("A wipe erases the snapshot and every file, and the changes on their way are never applied")
    func wipeErasesEverything() async throws {
        let listing = Samples.bicycle()
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()
        let draft = try await fixture.draft()
        _ = try await fixture.center.addPhoto(ListingCenterPhotoTests.jpeg, contentType: "image/jpeg", to: draft.id)
        await fixture.service.setError(.networkUnavailable, for: .apply)
        let pause = try await fixture.center.apply(.pause, to: listing.id)
        #expect(await eventually { await fixture.service.requests.count { $0.kind == .apply } == 1 })

        try await fixture.center.removeAll()
        #expect(await fixture.center.snapshot == .empty)
        #expect(try fixture.store.contentsOfDirectory(at: "listings").isEmpty)
        #expect(await fixture.center.outcome(of: pause) == nil)

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot == .empty)
        #expect(try fixture.store.contentsOfDirectory(at: "listings").isEmpty)
    }

    @Test("The answer to a change the backend had when the wipe came is dropped, and keeps nothing")
    func answerAfterWipeDropped() async throws {
        let sink = InMemoryLogSink()
        let clock = ManualClock(startDate: Samples.now)
        let base = InMemoryListingService(
            account: Samples.seller,
            categories: [CenterFixture.sports, CenterFixture.bicycles],
            now: { clock.date }
        )
        let service = CreateOnTheWire(base)
        let store = InMemoryFileStore()
        let center = ListingCenter(
            service: service,
            account: Samples.seller,
            store: store,
            timeZone: .gmt,
            clock: clock,
            now: { clock.date },
            log: Log(category: "app", sink: sink, minimumLevel: .debug)
        )
        try await center.start()
        await center.refresh([.categories])
        var draft = await center.makeDraft(in: Samples.bicycles)
        draft.content = CenterFixture.content
        try await center.saveDraft(draft)
        let write = try await center.submit(draft.id)
        #expect(await eventually { await service.isCreating })

        try await center.removeAll()
        await service.answer()
        _ = await sink.waitForEntry { $0.message.hasPrefix("Dropped the answer to the change") }

        #expect(await base.listings.count == 1)
        #expect(await center.snapshot == .empty)
        #expect(await center.outcome(of: write) == nil)
        #expect(try store.contentsOfDirectory(at: "listings/cache").isEmpty)
    }

    @Test("A refresh begun before the wipe keeps nothing it reads after it")
    func refreshAfterWipeDropped() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.center.start()
        await fixture.service.hold(.ownListings)
        let refresh = Task { await fixture.center.refresh() }
        #expect(await eventually { await fixture.service.requests.contains { $0.kind == .ownListings } })

        try await fixture.center.removeAll()
        await fixture.service.release(.ownListings)
        #expect(await refresh.value.isEmpty)
        #expect(await fixture.center.snapshot == .empty)
        #expect(try fixture.store.contentsOfDirectory(at: "listings").isEmpty)
    }

    @Test("A wipe the store refuses throws, with the snapshot empty, and erases the files when tried again")
    func lockedStoreWipedLater() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        fixture.store.fail([.remove], with: CoreError.deviceLocked)

        await #expect(throws: CoreError.deviceLocked) { try await fixture.center.removeAll() }
        #expect(await fixture.center.snapshot == .empty)
        fixture.store.stopFailing()
        try await fixture.center.removeAll()
        #expect(try fixture.store.contentsOfDirectory(at: "listings").isEmpty)
    }

    @Test("A centre wiped before it starts reads nothing kept, and sends and applies changes as usual")
    func wipeBeforeStart() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        _ = try await fixture.draft()

        let relaunched = fixture.relaunched()
        try await relaunched.removeAll()
        try await relaunched.start()
        await relaunched.refresh()
        #expect(await relaunched.snapshot.drafts.isEmpty)
        var draft = await relaunched.makeDraft(in: Samples.bicycles)
        draft.content = CenterFixture.content
        try await relaunched.saveDraft(draft)
        let write = try await relaunched.submit(draft.id)
        #expect(await relaunched.outcome(of: write) == .applied)
    }

    @Test("The centre adds one step to a data wipe, in its stop phase, which erases what it holds")
    func dataWipeStep() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        _ = try await fixture.draft()
        var registry = Registry()

        fixture.center.register(into: &registry)
        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()

        #expect(steps.map(\.id) == ["listings:listings"])
        #expect(steps.map(\.phase) == [.stop])
        #expect(report.isComplete)
        #expect(await fixture.center.snapshot == .empty)
        #expect(try fixture.store.contentsOfDirectory(at: "listings").isEmpty)
    }
}

/// A backend that answers as the in-memory one, except that a create, once it arrives, goes on until ``answer()``
/// whatever becomes of the task that made it, as a request already on the network does.
private actor CreateOnTheWire: ListingService {
    let base: InMemoryListingService
    /// Whether a create has arrived and waits for ``answer()``.
    private(set) var isCreating = false
    private var waiting: CheckedContinuation<Void, Never>?

    init(_ base: InMemoryListingService) {
        self.base = base
    }

    /// Lets the waiting create reach the in-memory backend and answer.
    func answer() {
        waiting?.resume()
        waiting = nil
    }

    func create(
        in category: ListingCategory.ID,
        _ content: ListingContent,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        await withCheckedContinuation { continuation in
            waiting = continuation
            isCreating = true
        }
        return try await base.create(in: category, content, key: key)
    }

    func categories() async throws(ListingsError) -> [ListingCategory] {
        try await base.categories()
    }

    func search(_ query: ListingQuery, page: String?) async throws(ListingsError) -> ListingResults {
        try await base.search(query, page: page)
    }

    func listing(_ id: Listing.ID) async throws(ListingsError) -> Listing {
        try await base.listing(id)
    }

    func ownListings(page: String?) async throws(ListingsError) -> ListingResults {
        try await base.ownListings(page: page)
    }

    func upload(_ photo: Listing.Photo.Upload, key: ListingWrite.ID) async throws(ListingsError) -> Listing.Photo {
        try await base.upload(photo, key: key)
    }

    func update(
        _ id: Listing.ID,
        in category: ListingCategory.ID,
        to content: ListingContent,
        baseRevision: String?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await base.update(id, in: category, to: content, baseRevision: baseRevision, key: key)
    }

    func apply(
        _ move: Listing.Move,
        to id: Listing.ID,
        closing: Listing.Closing?,
        key: ListingWrite.ID
    ) async throws(ListingsError) -> Listing {
        try await base.apply(move, to: id, closing: closing, key: key)
    }

    func delete(_ id: Listing.ID, key: ListingWrite.ID) async throws(ListingsError) {
        try await base.delete(id, key: key)
    }
}
