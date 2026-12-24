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

    @Test("A backend that asks for a longer wait than the backoff's is read again after its wait")
    func rateLimitedWaitsAsAsked() async throws {
        let service = AreaSample.service(on: clock)
        await service.setError(.rateLimited(retryAfter: .seconds(20)), for: .updates)
        let feed = makeFeed(service)

        await feed.start()
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(20)])
        #expect(feed.snapshot.phase == .unavailable(.rateLimited(retryAfter: .seconds(20))))
    }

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

    // MARK: Helpers

    /// A feed of the sample cover over `service`, on the test's clock, with waits the test knows.
    func makeFeed(
        _ service: InMemoryAreaPostService<String>,
        cover: AreaCover = AreaSample.cover,
        excluding: @escaping @Sendable (AreaPost<String>) -> Bool = { _ in false },
        log: Log = .disabled
    ) -> AreaFeed<String> {
        let clock = clock
        return AreaFeed(
            service: service,
            cover: cover,
            excluding: excluding,
            backoff: Self.backoff,
            clock: clock,
            now: { clock.date },
            log: log
        )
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
