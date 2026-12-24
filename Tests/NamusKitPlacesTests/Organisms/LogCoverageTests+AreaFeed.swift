import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing

// An area feed, driven through every phase over the in-memory service: it logs its phases and counts, never a post's
// body, ID, author, topics or labels, the query's words, or the cells.
extension LogCoverageTests {
    @Test("An area feed logs its phases, waits and counts, never a post, its author, its words or the cells")
    func logsNoCells() async throws {
        let run = AreaFeedRun(log: log)
        try await run.liveExpireAndPage()
        await run.endAndFail()
        await run.moveAndStop()

        let category = "places.area-feed"
        expectEntry(.info, category, "Started reading an area of 1 cells, with 0 posts kept")
        expectEntry(.debug, category, "Asked to start while started: nothing to do")
        expectEntry(.debug, category, "Left out a post the app excludes")
        expectEntry(.debug, category, "The stored posts ended: live with 1 posts")
        expectEntry(.debug, category, "1 posts expired")
        expectEntry(.info, category, "Loading older posts")
        expectEntry(.warning, category, "Couldn't load older posts: AreaPostError.unavailable")
        expectEntry(.debug, category, "A page of 1 older posts added 0; more to load: false")
        expectEntry(.debug, category, "Asked for older posts with none left: nothing to do")
        expectEntry(.warning, category, "The read ended: connecting, and reading again in 1.0 seconds")
        expectEntry(.debug, category, "Reading again")
        expectEntry(.warning, category, "Couldn't read: AreaPostError.unauthorized; reading again in 2.0 seconds")
        expectEntry(.error, category, "Couldn't read: AreaPostError.unsupported, for good")
        expectEntry(.info, category, "Moved to an area of 1 cells")
        expectEntry(.error, category, "Couldn't load older posts: AreaPostError.unsupported, for good")
        expectEntry(.warning, category, "No source answered: connecting, and reading again in 1.0 seconds")
        expectEntry(.info, category, "Stopped reading, with 0 posts kept")
        expectEntry(.debug, category, "Asked to stop while stopped: nothing to do")

        #expect(sink.entries.isEmpty == false)
        for entry in sink.entries {
            #expect(entry.category == category, "\(entry.category)")
            for text in run.personal {
                #expect(entry.message.contains(text) == false, "\(entry.message) shows \(text)")
            }
        }
    }
}

/// A feed of text posts with one that expires and one by a person the app excludes, on a clock the test moves, and
/// the steps that take it through every phase.
private struct AreaFeedRun {
    let clock = ManualClock()
    let hidden = AreaSample.person("person-hidden")
    let expiring: AreaPost<String>
    let excluded: AreaPost<String>
    let service: InMemoryAreaPostService<String>
    let feed: AreaFeed<String>

    init(log: Log) {
        let clock = clock
        let hidden = hidden
        expiring = AreaSample.post(
            "id-expiring",
            at: clock.date.addingTimeInterval(-60),
            topics: ["topic-bicycles"],
            labels: ["label-free"],
            expiringAt: clock.date + 60
        )
        excluded = AreaSample.post(
            "id-excluded",
            by: hidden,
            at: clock.date.addingTimeInterval(-30),
            topics: ["topic-bicycles"]
        )
        service = AreaSample.service(on: clock, posts: [expiring, excluded], pageSize: 1)
        feed = AreaFeed(
            service: service,
            cover: AreaSample.cover,
            query: AreaPostQuery(topics: ["topic-bicycles"]),
            excluding: { $0.author == hidden },
            backoff: Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(8), jitter: 0),
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    /// Text the feed's entries must never show: the posts' IDs, bodies, authors, topics and labels, the query's
    /// words, and every cell read.
    var personal: [String] {
        let cells = (AreaSample.here.cells + AreaSample.farAway.cells).map(\.rawValue)
        return cells + [
            expiring.id.rawValue, excluded.id.rawValue, expiring.body, excluded.body, hidden.rawValue,
            AreaSample.neighbour.rawValue, AreaSample.author.rawValue, "topic-bicycles", "label-free"
        ]
    }

    /// Starts the feed twice, until it's live; lets a post expire; and loads older posts, failing once, until none
    /// are left.
    func liveExpireAndPage() async throws {
        await feed.start()
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(60))
        _ = await feed.firstSnapshot { $0.posts.isEmpty }
        await service.setError(.unavailable, for: .page)
        await #expect(throws: AreaPostError.unavailable) { try await feed.loadOlder() }
        await service.setError(nil, for: .page)
        try await feed.loadOlder()
        try await feed.loadOlder()
    }

    /// Ends the read, fails the read after it, and fails the next for good.
    func endAndFail() async {
        await service.endStreams()
        await service.setError(.unauthorized, for: .updates)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await clock.waitForStartedSleeps(count: 3)
        await service.setError(.unsupported, for: .updates)
        clock.advance(by: .seconds(2))
        _ = await feed.firstSnapshot { $0.phase == .unavailable(.unsupported) }
    }

    /// Moves elsewhere, where no source answers and the backend doesn't page, and stops twice.
    func moveAndStop() async {
        await service.setError(nil, for: .updates)
        await service.setError(.unsupported, for: .page)
        await service.setReachable(false)
        await feed.move(to: AreaCover(cells: [AreaSample.farAway.cell]))
        _ = await feed.firstSnapshot { $0.phase == .connecting }
        await #expect(throws: AreaPostError.unsupported) { try await feed.loadOlder() }
        await feed.stop()
        await feed.stop()
    }
}
