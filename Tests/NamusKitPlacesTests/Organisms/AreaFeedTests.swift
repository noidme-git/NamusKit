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

    @Test(
        "A read no source answered, then ended, counts once: its wait stays, or grows to the wait a backend asks for",
        arguments: [
            (ending: nil, kept: 1),
            (ending: .unavailable, kept: 1),
            (ending: .rateLimited(retryAfter: .milliseconds(500)), kept: 1),
            (ending: .rateLimited(retryAfter: .seconds(5)), kept: 5)
        ] as [(ending: AreaPostError?, kept: Int)]
    )
    func incompleteThenEndCountsOnce(ending: AreaPostError?, kept: Int) async throws {
        let sink = InMemoryLogSink()
        let service = AreaSample.service(on: clock)
        await service.setReachable(false)
        let feed = makeFeed(service, log: Log(category: "app", sink: sink, now: { .distantPast }))
        await feed.start()
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(1)])

        // The same stream ends: the feed says it reads again after the wait it keeps, and keeps it.
        await service.endStreams(with: ending)
        #expect(await eventually { sink.entries.filter { $0.level == .warning }.count == 2 })
        let said = sink.entries.last { $0.level == .warning }?.message
        #expect(said?.hasSuffix("reading again in \(Duration.seconds(kept))") == true, "\(said ?? "")")
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(kept)])

        // The next read is the second failure in a row, so it waits the backoff's second wait.
        clock.advance(by: .seconds(kept))
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(2)])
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

    @Test(
        "A page the backend doesn't do, or answers in a way that can't be read, ends the older posts for good",
        arguments: [AreaPostError.unsupported, .malformed]
    )
    func loadOlderUnsupportedEnds(error: AreaPostError) async throws {
        let service = AreaSample.service(on: clock, posts: [AreaSample.post("stored", at: clock.date - 60)])
        await service.setError(error, for: .page)
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        await #expect(throws: error) { try await feed.loadOlder() }
        #expect(feed.snapshot.hasOlder == false)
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
