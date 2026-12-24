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

// The timers, and what the snapshots and pages show.
extension AreaFeedTests {
    // MARK: Timers

    @Test("A post leaves the feed when it expires, by the clock, and the next one's timer follows")
    func expiryTimerRemovesAtTheDate() async throws {
        let soon = AreaSample.post("soon", at: clock.date.addingTimeInterval(-60), expiringAt: clock.date + 60)
        let later = AreaSample.post("later", at: clock.date.addingTimeInterval(-30), expiringAt: clock.date + 120)
        let lasting = AreaSample.post("lasting", at: clock.date.addingTimeInterval(-90))
        let feed = makeFeed(AreaSample.service(on: clock, posts: [soon, later, lasting]))
        await feed.start()
        let live = await feed.firstSnapshot { $0.phase == .live }
        #expect(live?.posts == [later, soon, lasting])

        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(60)])
        clock.advance(by: .seconds(60))
        let first = await feed.firstSnapshot { $0.posts.count == 2 }
        #expect(first == AreaFeed.Snapshot(posts: [later, lasting], phase: .live, hasOlder: true))

        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(60)])
        clock.advance(by: .seconds(60))
        let second = await feed.firstSnapshot { $0.posts.count == 1 }
        #expect(second?.posts == [lasting])
        #expect(clock.sleeperCount == 0)
    }

    @Test(
        "A post that expires far off is looked at again each day, so no date a backend gives overflows the clock",
        arguments: [Date(timeIntervalSince1970: 9_223_372_036_854_775_807), Date(timeIntervalSinceReferenceDate: 1e30)]
    )
    func farExpiryWaitsADayAtATime(expiration: Date) async throws {
        let far = AreaSample.post("far", at: clock.date.addingTimeInterval(-60), expiringAt: expiration)
        let feed = makeFeed(AreaSample.service(on: clock, posts: [far]))
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(86_400)])
        clock.advance(by: .seconds(86_400))
        await clock.waitForStartedSleeps(count: 2)
        #expect(clock.pendingWaits == [.seconds(86_400)])
        #expect(feed.snapshot.posts == [far])
    }

    @Test("Moving drops the old area's posts, read and timers, and reads the new one at once, from the start")
    func moveResets() async throws {
        let expiring = AreaSample.post("here", at: clock.date.addingTimeInterval(-60), expiringAt: clock.date + 600)
        let farAway = AreaSample.post("far", at: clock.date.addingTimeInterval(-30), in: AreaSample.farAway)
        let service = AreaSample.service(on: clock, posts: [expiring, farAway])
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        // The old read ends, so the feed waits to read again and to remove the expiring post.
        await service.endStreams()
        _ = await feed.firstSnapshot { $0.phase == .connecting }
        await clock.waitForSleepers(count: 2)

        var snapshots = feed.snapshots().makeAsyncIterator()
        _ = await snapshots.next()
        let elsewhere = AreaCover(cells: [AreaSample.farAway.cell])
        await feed.move(to: elsewhere)
        #expect(clock.sleeperCount == 0)
        #expect(await snapshots.next() == AreaFeed.Snapshot(posts: [], phase: .loading, hasOlder: true))
        let live = await feed.firstSnapshot { $0.phase == .live }
        #expect(live?.posts == [farAway])
        #expect(await service.requests.last == .updates(in: elsewhere, matching: AreaPostQuery()))

        // A move with a query reads with it from then on; one without keeps it.
        let query = AreaPostQuery(topics: ["found"])
        await feed.move(to: AreaSample.cover, query: query)
        await feed.move(to: elsewhere)
        _ = await feed.firstSnapshot { $0.phase == .live }
        #expect(await service.requests.last == .updates(in: elsewhere, matching: query))
        #expect(await eventually { service.watcherCount == 1 })
    }

    @Test("Stopping ends the read and both timers, keeps the snapshot, and starting again reads from the start")
    func stopCancelsTimers() async throws {
        let expiring = AreaSample.post("here", at: clock.date.addingTimeInterval(-60), expiringAt: clock.date + 600)
        let service = AreaSample.service(on: clock, posts: [expiring])
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        // Unreachable, the read after the end stays open, with no source answering, and waits to read again.
        await service.setReachable(false)
        await service.endStreams()
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(1))
        await clock.waitForStartedSleeps(count: 3)
        #expect(clock.pendingWaits == [.seconds(2), .seconds(599)])
        #expect(service.watcherCount == 1)

        await feed.stop()
        #expect(clock.sleeperCount == 0)
        #expect(await eventually { service.watcherCount == 0 })
        #expect(feed.snapshot == AreaFeed.Snapshot(posts: [expiring], phase: .connecting, hasOlder: true))
        let reads = await service.requests.count
        clock.advance(by: .seconds(3_600))
        #expect(await service.requests.count == reads)

        // Started again after the post has expired, the feed removes it and reads from the start.
        await service.setReachable(true)
        await feed.start()
        let live = await feed.firstSnapshot { $0.phase == .live }
        #expect(live == AreaFeed.Snapshot(posts: [], phase: .live, hasOlder: true))
        #expect(await service.requests.count == reads + 1)
    }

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
