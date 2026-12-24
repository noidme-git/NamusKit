import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

/// A live feed of an area over the in-memory service, on a clock the test moves: its phases as the read goes, the
/// posts it shows, and the timers it runs.
@Suite("Area feed: an area's posts as they come, through every phase of the read", .timeLimit(.minutes(1)))
struct AreaFeedTests {
    /// The test's clock, whose date is the service's and the feed's.
    let clock = ManualClock()

    /// Waits with no jitter, so a test knows each one: 1, 2, 4, then 8 seconds at most.
    static let backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(8), jitter: 0)

    // MARK: Phases

    @Test("Started, a feed is loading with the stored posts as they come, then live, and new posts follow")
    func loadingThenLive() async throws {
        let older = AreaSample.post("older", at: clock.date.addingTimeInterval(-120))
        let newer = AreaSample.post("newer", at: clock.date.addingTimeInterval(-60))
        let service = AreaSample.service(on: clock, posts: [older, newer])
        let feed = makeFeed(service)
        var snapshots = feed.snapshots().makeAsyncIterator()
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [], phase: .loading, hasOlder: true))

        await feed.start()
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [newer], phase: .loading, hasOlder: true))
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [newer, older], phase: .loading, hasOlder: true))
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [newer, older], phase: .live, hasOlder: true))

        let latest = AreaSample.post("latest", at: clock.date)
        await service.receive(latest)
        #expect(await snapshots.next() == AreaFeed.Snapshot(
            posts: [latest, newer, older],
            phase: .live,
            hasOlder: true
        ))
        #expect(feed.snapshot.posts == [latest, newer, older])
    }

    @Test("A read no source answers is connecting, not an empty area")
    func endWithNoSourceIsConnectingNotEmpty() async throws {
        let stored = AreaSample.post("stored", at: clock.date.addingTimeInterval(-60))
        let service = AreaSample.service(on: clock, posts: [stored])
        await service.setReachable(false)
        let feed = makeFeed(service)

        await feed.start()
        let settled = await feed.firstSnapshot { $0.phase != .loading }
        #expect(settled == AreaFeed.Snapshot(posts: [], phase: .connecting, hasOlder: true))
    }

    // MARK: Reading again

    @Test("A read that ends is connecting with its posts, and reads again after waits that grow until one is live")
    func streamEndResubscribesWithBackoff() async throws {
        let stored = AreaSample.post("stored", at: clock.date.addingTimeInterval(-60))
        let service = AreaSample.service(on: clock, posts: [stored])
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        // Unreachable, each read again ends with no source answering, and the waits grow.
        await service.setReachable(false)
        await service.endStreams()
        let connecting = await feed.firstSnapshot { $0.phase == .connecting }
        #expect(connecting?.posts == [stored])
        for wait in [1, 2] {
            await clock.waitForSleepers(count: 1)
            #expect(clock.pendingWaits == [.seconds(wait)])
            clock.advance(by: .seconds(wait))
        }
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(4)])
        #expect(feed.snapshot == AreaFeed.Snapshot(posts: [stored], phase: .connecting, hasOlder: true))

        // Reachable again, the next read is live, and each read replaced the one before it.
        await service.setReachable(true)
        clock.advance(by: .seconds(4))
        let live = await feed.firstSnapshot { $0.phase == .live }
        #expect(live?.posts == [stored])
        #expect(await eventually { service.watcherCount == 1 })
        #expect(await service.requests.filter { $0.kind == .updates }.count == 4)

        // Once live, the wait after the next end starts again from the first.
        await service.endStreams()
        _ = await feed.firstSnapshot { $0.phase == .connecting }
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(1)])
    }

    @Test("A read that fails is unavailable with its error and its posts, and reads again after a wait")
    func unauthorizedIsUnavailableThenRetries() async throws {
        let stored = AreaSample.post("stored", at: clock.date.addingTimeInterval(-60))
        let service = AreaSample.service(on: clock, posts: [stored])
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        // A stream that ends with an error fails the read, as a read that can't start does.
        await service.endStreams(with: .unauthorized)
        let ended = await feed.firstSnapshot { $0.phase != .live }
        #expect(ended == AreaFeed.Snapshot(posts: [stored], phase: .unavailable(.unauthorized), hasOlder: true))
        await service.setError(.unauthorized, for: .updates)
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(1)])
        clock.advance(by: .seconds(1))
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(2)])
        #expect(feed.snapshot == AreaFeed.Snapshot(posts: [stored], phase: .unavailable(.unauthorized), hasOlder: true))

        await service.setError(nil, for: .updates)
        clock.advance(by: .seconds(2))
        let live = await feed.firstSnapshot { $0.phase == .live }
        #expect(live?.posts == [stored])
    }

    @Test(
        "A read the backend doesn't do, or answers in a way that can't be read, is unavailable for good",
        arguments: [AreaPostError.unsupported, .malformed]
    )
    func unsupportedIsFinal(error: AreaPostError) async throws {
        let service = AreaSample.service(on: clock)
        await service.setError(error, for: .updates)
        let feed = makeFeed(service)

        await feed.start()
        let failed = await feed.firstSnapshot { $0.phase != .loading }
        #expect(failed?.phase == .unavailable(error))
        #expect(await feed.isWaitingToReadAgain == false)
        #expect(clock.sleeperCount == 0)
    }

    @Test(
        "A backend's wait, when longer than the backoff's, is kept, up to the backoff's longest",
        arguments: [(asked: 5, waited: 5), (asked: 600, waited: 8)]
    )
    func rateLimitedWaitsAsAsked(asked: Int, waited: Int) async throws {
        let service = AreaSample.service(on: clock)
        await service.setError(.rateLimited(retryAfter: .seconds(asked)), for: .updates)
        let feed = makeFeed(service)

        await feed.start()
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(waited)])
        #expect(feed.snapshot.phase == .unavailable(.rateLimited(retryAfter: .seconds(asked))))
    }

    @Test("By default the first wait is a second, up to half of it taken away at random by the feed's random source")
    func defaultBackoffJitterComesFromTheRandomSource() async throws {
        let service = AreaSample.service(on: clock)
        await service.setError(.unavailable, for: .updates)
        let clock = clock
        let feed = AreaFeed(
            service: service,
            cover: AreaSample.cover,
            clock: clock,
            now: { clock.date },
            randomUnit: { 1 },
            log: .disabled
        )

        await feed.start()
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.milliseconds(500)])
    }

    // MARK: Helpers

    /// A feed of the sample cover over `service`, on the test's clock, with waits the test knows.
    func makeFeed(
        _ service: InMemoryAreaPostService<String>,
        cover: AreaCover = AreaSample.cover,
        query: AreaPostQuery = AreaPostQuery(),
        excluding: @escaping @Sendable (AreaPost<String>) -> Bool = { _ in false },
        log: Log = .disabled
    ) -> AreaFeed<String> {
        let clock = clock
        return AreaFeed(
            service: service,
            cover: cover,
            query: query,
            excluding: excluding,
            backoff: Self.backoff,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }
}

// What the snapshots and pages show.
extension AreaFeedTests {
    // MARK: Snapshots and pages

    @Test("A snapshot equal to the last isn't handed on: a second start, others' withdrawals, the same posts again")
    func equalSnapshotsNotRepeated() async throws {
        let stored = AreaSample.post("stored", at: clock.date.addingTimeInterval(-60))
        let service = AreaSample.service(on: clock, posts: [stored])
        let feed = makeFeed(service)
        var snapshots = feed.snapshots().makeAsyncIterator()
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [], phase: .loading, hasOlder: true))

        await feed.start()
        await feed.start()
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [stored], phase: .loading, hasOlder: true))
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [stored], phase: .live, hasOlder: true))

        // Someone else's withdrawal of the post changes nothing, and reading again brings the same post: only the
        // phases change.
        let stranger = AreaSample.person("stranger")
        await service.receive(AreaPost.Deletion(author: stranger, targets: [.post(stored.id)], date: clock.date))
        await service.endStreams()
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [stored], phase: .connecting, hasOlder: true))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [stored], phase: .live, hasOlder: true))

        let latest = AreaSample.post("latest", at: clock.date)
        await service.receive(latest)
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [latest, stored], phase: .live, hasOlder: true))
    }

    @Test("Older posts come a page at a time after those shown, from the same place after a failure, until the last")
    func loadOlderAppendsAndEnds() async throws {
        let older = (1...5).map { AreaSample.post("older-\($0)", at: clock.date.addingTimeInterval(Double($0) - 100)) }
        let service = AreaSample.service(on: clock, posts: older, pageSize: 2)
        let feed = makeFeed(service, query: AreaPostQuery(includesStored: false))
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }
        let latest = AreaSample.post("latest", at: clock.date)
        await service.receive(latest)
        #expect(await feed.firstSnapshot { $0.posts == [latest] } != nil)

        try await feed.loadOlder()
        #expect(feed.snapshot == AreaFeed.Snapshot(posts: [latest, older[4]], phase: .live, hasOlder: true))

        await service.setError(.unavailable, for: .page)
        await #expect(throws: AreaPostError.unavailable) { try await feed.loadOlder() }
        #expect(feed.snapshot.posts == [latest, older[4]])
        await service.setError(nil, for: .page)

        try await feed.loadOlder()
        #expect(feed.snapshot.posts == [latest, older[4], older[3], older[2]])
        try await feed.loadOlder()
        #expect(feed.snapshot == AreaFeed.Snapshot(posts: [latest] + older.reversed(), phase: .live, hasOlder: false))

        // With no older posts left, loading more asks for nothing.
        let asked = await service.requests.count
        try await feed.loadOlder()
        #expect(await service.requests.count == asked)
    }

    @Test("A page asked for before a move is dropped, and a load while one is on its way asks for nothing more")
    func olderPageAfterMoveIsDropped() async throws {
        let here = AreaSample.post("here", at: clock.date.addingTimeInterval(-60))
        let service = AreaSample.service(on: clock, posts: [here])
        let feed = makeFeed(service, query: AreaPostQuery(includesStored: false))
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        await service.hold(.page)
        let loading = Task { try await feed.loadOlder() }
        #expect(await eventually { await service.requests.last?.kind == .page })
        try await feed.loadOlder()
        #expect(await service.requests.filter { $0.kind == .page }.count == 1)

        let elsewhere = AreaCover(cells: [AreaSample.farAway.cell])
        await feed.move(to: elsewhere)
        _ = await feed.firstSnapshot { $0.phase == .live }
        await service.release(.page)
        try await loading.value
        #expect(feed.snapshot == AreaFeed.Snapshot(posts: [], phase: .live, hasOlder: true))
    }

    @Test("A post the app excludes never shows: stored, new, or on a page of older posts")
    func excludedNeverShown() async throws {
        let hidden = AreaSample.person("hidden")
        let storedHidden = AreaSample.post("stored-hidden", by: hidden, at: clock.date.addingTimeInterval(-60))
        let stored = AreaSample.post("stored", at: clock.date.addingTimeInterval(-50))
        let service = AreaSample.service(on: clock, posts: [storedHidden, stored])
        let feed = makeFeed(service, excluding: { $0.author == hidden })
        await feed.start()
        let live = await feed.firstSnapshot { $0.phase == .live }
        #expect(live?.posts == [stored])

        await service.receive(AreaSample.post("new-hidden", by: hidden, at: clock.date))
        let new = AreaSample.post("new", at: clock.date)
        await service.receive(new)
        let shown = await feed.firstSnapshot { $0.posts.count == 2 }
        #expect(shown?.posts == [new, stored])

        try await feed.loadOlder()
        #expect(feed.snapshot == AreaFeed.Snapshot(posts: [new, stored], phase: .live, hasOlder: false))
    }
}

extension AreaFeed {
    /// The first snapshot from now on that meets `condition`, the one now among them; nil if the feed's stream ends
    /// first.
    nonisolated func firstSnapshot(where condition: (Snapshot) -> Bool) async -> Snapshot? {
        for await snapshot in snapshots() where condition(snapshot) {
            return snapshot
        }
        return nil
    }
}
