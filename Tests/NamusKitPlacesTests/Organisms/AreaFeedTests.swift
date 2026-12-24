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
