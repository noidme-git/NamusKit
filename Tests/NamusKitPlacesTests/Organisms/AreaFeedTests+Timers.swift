import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

// The feed's timers: a post leaves as it expires, and moving or stopping ends the read and the timers.
extension AreaFeedTests {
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
}
