import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

// Reading again: after a read ends or fails, the waits it takes, and the failures that end it for good.
extension AreaFeedTests {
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
    }

    @Test("A read that ends right after it's live is one more failure in a row, so the waits go on growing")
    func endRightAfterLiveStillBacksOff() async throws {
        let service = AreaSample.service(on: clock, posts: [AreaSample.post("stored", at: clock.date - 60)])
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }

        for wait in [1, 2, 4] {
            await service.endStreams()
            _ = await feed.firstSnapshot { $0.phase == .connecting }
            await clock.waitForSleepers(count: 1)
            #expect(clock.pendingWaits == [.seconds(wait)])
            clock.advance(by: .seconds(wait))
            _ = await feed.firstSnapshot { $0.phase == .live }
        }
    }

    @Test(
        "A read that held live for the backoff's longest wait starts the waits again; one that held less doesn't",
        arguments: [(held: 7, waited: 4), (held: 8, waited: 1)]
    )
    func endAfterHoldingStartsAgain(held: Int, waited: Int) async throws {
        let service = AreaSample.service(on: clock, posts: [AreaSample.post("stored", at: clock.date - 60)])
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .live }
        for wait in [1, 2] {
            await service.endStreams()
            _ = await feed.firstSnapshot { $0.phase == .connecting }
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(wait))
            _ = await feed.firstSnapshot { $0.phase == .live }
        }

        clock.advance(by: .seconds(held))
        await service.endStreams()
        _ = await feed.firstSnapshot { $0.phase == .connecting }
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(waited)])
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
        "A read no source answered, then failed for good, doesn't read again",
        arguments: [AreaPostError.unsupported, .malformed]
    )
    func unsupportedAfterIncompleteEndIsFinal(error: AreaPostError) async throws {
        let service = AreaSample.service(on: clock)
        await service.setReachable(false)
        let feed = makeFeed(service)
        await feed.start()
        _ = await feed.firstSnapshot { $0.phase == .connecting }
        await clock.waitForSleepers(count: 1)

        await service.endStreams(with: error)
        let failed = await feed.firstSnapshot { $0.phase != .connecting }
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
            query: AreaPostQuery(),
            policy: AreaFeedState.Policy(),
            excluding: { _ in false },
            backoff: AreaFeed<String>.defaultBackoff,
            clock: clock,
            now: { clock.date },
            randomUnit: { 1 },
            log: .disabled
        )

        await feed.start()
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.milliseconds(500)])
    }
}
