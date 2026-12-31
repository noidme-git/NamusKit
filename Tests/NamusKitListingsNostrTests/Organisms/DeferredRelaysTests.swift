import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// The service on a real pool whose health defers a write at a relay. A listing or a saved listing that the app's
/// relay's write pause holds back is rate-limited until the pause ends, and is sent again then. A delete, a pause or a
/// close without a deal that the app's relay took stands at once, a delete's photos coming down then too, and fails as
/// `ListingsError.serverUnavailable` while a mirror the pool rests, or whose writes it pauses, waits for it: sent again
/// once the pool's clock ends the wait, it reaches that mirror.
@Suite(.timeLimit(.minutes(1)))
struct DeferredRelaysTests {
    let clock = ManualClock()
    let app: PlayedRelay
    let mirror: PlayedRelay
    let store = InMemoryFileStore()
    let categories: CategoryTree

    init() throws {
        app = PlayedRelay(url: Marketplace.appURL, clock: clock)
        mirror = PlayedRelay(url: Marketplace.mirrorURL, clock: clock)
        categories = try Samples.categories()
    }

    /// A service over a pool of `relays`, the app's first, copying listings to the others, with photos on `photos`, on
    /// the test's clock.
    func service(over relays: [PlayedRelay], photos: BlossomClient? = nil) -> (NostrListingService, RelayPool) {
        let pool = RelayPool(relays: relays.map(\.relay), clock: clock, now: { Samples.now })
        let service = NostrListingService(
            pool: pool,
            signer: LocalSigner(Samples.seller),
            codec: ListingEventCodec(categories: categories),
            configuration: .init(
                relay: Marketplace.appURL,
                indexing: Marketplace.indexing,
                mirrorRelays: Set(relays.dropFirst().map(\.url))
            ),
            store: store,
            photos: photos,
            now: { Samples.now }
        )
        return (service, pool)
    }

    /// Starts `pool`, with each of `relays` serving its socket until the pool stops.
    func start(_ pool: RelayPool, serving relays: [PlayedRelay]) async throws -> [Task<Void, any Error>] {
        let serving = relays.map { relay in Task { try await relay.serve() } }
        await pool.start()
        for relay in relays {
            await relay.waitUntilOpen()
        }
        return serving
    }

    /// The mirror takes the listing, then its health defers writes to it: paused after a rate limit, or resting after
    /// errors, while the app's relay takes the deletion.
    @Test(arguments: [["rate-limited: slow down"], Array(repeating: "error: the disk is full", count: 3)])
    func aMirrorThePoolDefersAtIsSentTheDeletionOnceItsWaitEnds(answers: [String]) async throws {
        let (service, pool) = service(over: [app, mirror])
        let serving = try await start(pool, serving: [app, mirror])
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-0")).id
        for (index, answer) in answers.enumerated() {
            await mirror.answer(answer)
            _ = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-\(index + 1)"))
        }

        await #expect(throws: ListingsError.serverUnavailable) {
            try await service.delete(listing, key: .sample("delete-1"))
        }
        #expect(await mirror.received.map(\.kind).contains(.deletion) == false)

        clock.advance(by: .seconds(60))
        try await service.delete(listing, key: .sample("delete-1"))

        #expect(await mirror.received.last?.kind == .deletion)
        await pool.stop()
        serving.forEach { $0.cancel() }
    }

    /// The mirror takes the listing, then its writes are paused after a rate limit, while the app's relay takes the
    /// deletion a pause or a close without a deal sends.
    @Test(arguments: [Listing.Move.pause, .close])
    func aMoveThatWithdrawsWaitsForAMirrorThePoolDefersAt(move: Listing.Move) async throws {
        let (service, pool) = service(over: [app, mirror])
        let serving = try await start(pool, serving: [app, mirror])
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-0")).id
        await mirror.answer("rate-limited: slow down")
        _ = try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-1"))

        await #expect(throws: ListingsError.serverUnavailable) {
            try await service.apply(move, to: listing, closing: nil, key: .sample("move-1"))
        }
        #expect(await mirror.received.map(\.kind).contains(.deletion) == false)

        clock.advance(by: .seconds(60))
        let moved = try await service.apply(move, to: listing, closing: nil, key: .sample("move-1"))

        #expect(moved.state == (move == .pause ? .paused : .closed))
        #expect(await mirror.received.last?.kind == .deletion)
        #expect(await app.received.filter { $0.kind == .deletion }.count == 1)
        await pool.stop()
        serving.forEach { $0.cancel() }
    }

    @Test func aDeleteAMirrorThePoolDefersAtTakesThePhotosDownAtOnceAndReachesTheMirrorLater() async throws {
        let server = DeletionTests.blossomServer()
        let photos = BlossomClient(
            servers: [server.baseURL], route: server.makeRoute(), retryPolicy: .never, timeout: nil,
            clock: ImmediateClock(), now: { Samples.now }
        )
        let (service, pool) = service(over: [app, mirror], photos: photos)
        let serving = try await start(pool, serving: [app, mirror])
        let photo = try await service.upload(DeletionTests.pickedPhoto(), key: .sample("upload-1"))
        var content = Samples.content()
        content.photos = [photo]
        let listing = try await service.create(in: Samples.bicycles, content, key: .sample("write-0")).id
        await mirror.answer("rate-limited: slow down")
        content.photos = []
        _ = try await service.create(in: Samples.bicycles, content, key: .sample("write-1"))

        await #expect(throws: ListingsError.serverUnavailable) {
            try await service.delete(listing, key: .sample("delete-1"))
        }

        let url = try #require(photo.url)
        #expect(DeletionTests.deletedFiles(on: server).contains(url.lastPathComponent))
        clock.advance(by: .seconds(60))
        try await service.delete(listing, key: .sample("delete-1"))
        #expect(await mirror.received.last?.kind == .deletion)
        await pool.stop()
        serving.forEach { $0.cancel() }
    }

    @Test func aChangeThePoolDefersAtTheAppsRelayIsSentAgainOnceItsWaitEnds() async throws {
        let (service, pool) = service(over: [app])
        let serving = try await start(pool, serving: [app])
        let key = ListingWrite.ID.sample("write-1")
        await app.answer("rate-limited: slow down")
        await #expect(throws: ListingsError.rateLimited(retryAfter: nil)) {
            try await service.create(in: Samples.bicycles, Samples.content(), key: key)
        }

        await #expect(throws: ListingsError.rateLimited(retryAfter: .seconds(60))) {
            try await service.create(in: Samples.bicycles, Samples.content(), key: key)
        }
        #expect(await app.received.count == 1)

        clock.advance(by: .seconds(60))
        _ = try await service.create(in: Samples.bicycles, Samples.content(), key: key)

        #expect(await app.received.count == 2)
        await pool.stop()
        serving.forEach { $0.cancel() }
    }

    @Test func aSavedListingThePoolDefersAtTheAppsRelayIsSentOnceItsWaitEnds() async throws {
        let (service, pool) = service(over: [app])
        let serving = try await start(pool, serving: [app])
        let bicycle = Listing.ID.sample("30402:\(Samples.buyer.publicKey.hexEncodedString()):bike")
        await app.answer("rate-limited: slow down")
        await #expect(throws: ListingsError.rateLimited(retryAfter: nil)) {
            try await service.create(in: Samples.bicycles, Samples.content(), key: .sample("write-1"))
        }

        await #expect(throws: ListingsError.rateLimited(retryAfter: .seconds(60))) {
            try await service.setSaved(true, for: bicycle, key: .sample("save-1"))
        }
        #expect(await app.received.count == 1)

        clock.advance(by: .seconds(60))
        try await service.setSaved(true, for: bicycle, key: .sample("save-1"))

        #expect(await app.received.map(\.kind) == [.classifiedListing, .bookmarks])
        await pool.stop()
        serving.forEach { $0.cancel() }
    }
}
