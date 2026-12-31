import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// What the centre keeps carries over a relaunch: the snapshot's parts, drafts and changes on their way, sent again
/// under their keys. A file in a newer version stays as it is, and a store that can't be read yet starts nothing.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterRelaunchTests {
    @Test("Drafts and the parts refreshed are there after a relaunch, with their dates")
    func keptAcrossRelaunch() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        let draft = try await fixture.draft()

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        let snapshot = await relaunched.snapshot
        #expect(snapshot.drafts == [draft])
        #expect(snapshot.ownListings == [Samples.bicycle()])
        #expect(snapshot.categories == (await fixture.center.snapshot.categories))
        #expect(snapshot.refreshDates[.ownListings] == Samples.now)
    }

    @Test("A draft's file in a newer version is skipped and left as it is")
    func newerDraftLeftAsItIs() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await fixture.draft()
        let path = try #require(try Self.files(in: "listings/drafts", of: fixture.store).first)
        let newer = try Self.inVersion(3, try #require(try fixture.store.load(path)))
        try fixture.store.save(newer, to: path)

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot.drafts.isEmpty)
        _ = await relaunched.makeDraft(in: Samples.bicycles)
        #expect(try fixture.store.load(path) == newer)
        #expect(await relaunched.snapshot.drafts.contains { $0.id == draft.id } == false)
    }

    @Test("A cached part's file in a newer version is skipped, and a refresh doesn't write over it")
    func newerCacheLeftAsItIs() async throws {
        let fixture = CenterFixture(listings: [Samples.bicycle()])
        try await fixture.start()
        let path = "listings/cache/own-listings"
        let newer = try Self.inVersion(3, try #require(try fixture.store.load(path)))
        try fixture.store.save(newer, to: path)

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot.ownListings.isEmpty)
        await relaunched.refresh([.ownListings])
        #expect(await relaunched.snapshot.ownListings == [Samples.bicycle()])
        #expect(try fixture.store.load(path) == newer)
    }

    @Test("A store that can't be read yet makes start throw and start nothing; a later start goes on")
    func lockedStore() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        await fixture.service.setError(.networkUnavailable, for: .create)
        let draft = try await fixture.draft()
        let write = try await fixture.center.submit(draft.id)
        #expect(await eventually { await fixture.service.requests.contains { $0.kind == .create } })
        await fixture.center.stop()
        await fixture.service.setError(nil, for: .create)
        // Held, so the draft the store gives back is still there to see: the create applied removes it.
        await fixture.service.hold(.create)

        fixture.store.fail(with: CoreError.deviceLocked)
        let relaunched = fixture.relaunched()
        await #expect(throws: CoreError.deviceLocked) { try await relaunched.start() }
        #expect(await relaunched.snapshot == .empty)

        fixture.store.stopFailing()
        // The relaunch sends the submit again at once: held, so the draft is read before the answer removes it.
        await fixture.service.hold(.create)
        try await relaunched.start()
        #expect(await relaunched.snapshot.drafts.map(\.id) == [draft.id])
        await fixture.service.release(.create)
        #expect(await relaunched.outcome(of: write) == .applied)
        #expect(await fixture.service.listings.count == 1)
    }

    @Test("A change whose answer was lost is sent again by the next launch, and the backend makes one listing")
    func lostAnswerSentAgain() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        await fixture.service.hold(.create)
        let draft = try await fixture.draft()
        let write = try await fixture.center.submit(draft.id)
        #expect(await eventually { await fixture.service.requests.contains { $0.kind == .create } })
        await fixture.center.stop()

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await eventually { await fixture.service.requests.count { $0.kind == .create } == 2 })
        await fixture.service.release(.create)

        #expect(await relaunched.outcome(of: write) == .applied)
        #expect(await fixture.service.listings.count == 1)
        #expect(await relaunched.snapshot.ownListings.count == 1)
        #expect(await relaunched.snapshot.drafts.isEmpty)
        #expect(await fixture.service.requests.filter { $0.kind == .create } == [
            .create(in: Samples.bicycles, key: write), .create(in: Samples.bicycles, key: write)
        ])
    }

    @Test("A change the backend took but the app closed before applying is sent again by the next launch, applied once")
    func acceptedButNotAppliedSentAgain() async throws {
        let fixture = CenterFixture()
        var first: ListingCenter? = fixture.relaunched()
        try await first?.start()
        await first?.refresh()
        var draft = try #require(await first?.makeDraft(in: Samples.bicycles))
        draft.content = CenterFixture.content
        try await first?.saveDraft(draft)
        await fixture.service.hold(.create)
        let write = try #require(try await first?.submit(draft.id))
        #expect(await eventually { await fixture.service.requests.contains { $0.kind == .create } })
        await first?.stop()
        weak let closed = first
        first = nil
        #expect(await eventually { closed == nil })
        let saves = fixture.store.callCount(of: .save)
        await fixture.service.release(.create)
        // The outbox keeps the change as the backend took it; nothing applies the answer.
        #expect(await eventually { fixture.store.callCount(of: .save) > saves })

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.outcome(of: write) == .applied)
        #expect(await fixture.service.requests.filter { $0.kind == .create } == [
            .create(in: Samples.bicycles, key: write), .create(in: Samples.bicycles, key: write)
        ])
        #expect(await fixture.service.listings.count == 1)
        #expect(await relaunched.snapshot.ownListings.count == 1)
        #expect(await relaunched.snapshot.drafts.isEmpty)
    }

    @Test("A draft made while start waits on the store is kept, not written over by what start read")
    func draftMadeWhileStarting() async throws {
        let gate = GatedFileStore(holding: "listings/outbox")
        let fixture = CenterFixture(store: FaultInjectingFileStore(gate))
        let center = fixture.center
        async let started: Void = center.start()
        #expect(await eventually { gate.isHolding })
        let draft = await center.makeDraft(in: Samples.bicycles)
        gate.open()
        try await started

        #expect(await center.snapshot.drafts.map(\.id) == [draft.id])
        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot.drafts.map(\.id) == [draft.id])
    }

    @Test("A relaunch uploads only the photos left, and the submit that waits for them goes once they're uploaded")
    func uploadsResumed() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let draft = try await ListingCenterPhotoTests.emptyDraft(in: fixture)
        let jpeg = ListingCenterPhotoTests.jpeg
        let first = try await fixture.center.addPhoto(jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await ListingCenterPhotoTests.uploaded(first.id, in: draft.id, of: fixture.center))
        await fixture.service.hold(.upload)
        let second = try await fixture.center.addPhoto(jpeg, contentType: "image/jpeg", to: draft.id)
        #expect(await eventually {
            await ListingCenterPhotoTests.uploads(of: fixture.service) == [first.id, second.id]
        })
        let write = try await fixture.center.submit(draft.id)
        await fixture.center.stop()

        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot.drafts.first?.content.photos.map { $0.url != nil } == [true, false])
        #expect(await eventually {
            await ListingCenterPhotoTests.uploads(of: fixture.service) == [first.id, second.id, second.id]
        })
        await fixture.service.release(.upload)

        #expect(await relaunched.outcome(of: write) == .applied)
        let listing = try #require(await relaunched.snapshot.ownListings.first)
        #expect(listing.content.photos.map(\.id) == [first.id, second.id])
        #expect(listing.content.photos.allSatisfy { $0.url != nil })
        #expect(await fixture.service.requests.count { $0.kind == .create } == 1)
    }

    // MARK: Helpers

    /// The paths of the files directly in `directory` of `store`.
    static func files(in directory: String, of store: some FileStore) throws -> [String] {
        try store.contentsOfDirectory(at: directory).map { "\(directory)/\($0)" }
    }

    /// `file`, a file the centre wrote in its current version, 2, as a later version would label it: the version
    /// number, one byte below 128, then the same payload.
    static func inVersion(_ version: UInt8, _ file: Data) throws -> Data {
        try #require(file.first == 2)
        return Data([version]) + file.dropFirst()
    }
}
