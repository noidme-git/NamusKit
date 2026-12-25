import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// How the in-memory relay takes expiry (NIP-40), on the date the test moves: it refuses an event that has expired as
/// it comes, and keeps one that expires once it's kept, as a relay keeps it until it deletes it in its own time, so it
/// still keeps out an older version of its thing; a read through the seam leaves it out from its expiry, as a pool's
/// relays drop it.
extension InMemoryRelayTests {
    @Test(arguments: [0, -60])
    func anEventThatHasExpiredIsRefused(expiringAfter seconds: Int) async throws {
        let expired = try event(tags: [.expiration(clock.date.addingTimeInterval(Double(seconds)))], after: -120)

        #expect(await publish(expired) == .refused(RelayReason("invalid: event expired")))
        #expect(await relay.storedEvents.isEmpty)
    }

    @Test func anEventIsServedUntilItsExpiryAndKeptUnservedFromThen() async throws {
        let offer = try event("until noon", tags: [.expiration(clock.date.addingTimeInterval(60))])
        #expect(await publish(offer) == .accepted(RelayReason("")))

        clock.advance(by: .seconds(59))
        #expect(await relay.storedEvents == [offer])
        #expect(try await stored() == [offer])
        #expect(try await relay.fetch([Filter()]).events == [offer])

        clock.advance(by: .seconds(1))
        #expect(await relay.storedEvents == [offer])
        #expect(try await stored().isEmpty)
        #expect(try await relay.fetch([Filter()]).events.isEmpty)
    }

    @Test func anExpiredEventSentAgainIsRefusedAsExpiredThoughItsKept() async throws {
        let offer = try event("until noon", tags: [.expiration(clock.date.addingTimeInterval(60))])
        _ = await publish(offer)

        clock.advance(by: .seconds(60))

        #expect(await publish(offer) == .refused(RelayReason("invalid: event expired")))
        #expect(await relay.storedEvents == [offer])
    }

    @Test func aVersionThatExpiredStillKeepsOutAnOlderOne() async throws {
        let older = try listing("bike", "older", after: 0)
        let expiry = Event.Tag.expiration(clock.date.addingTimeInterval(60))
        let newer = try event("newer", kind: .classifiedListing, tags: [.identifier("bike"), expiry], after: 10)
        _ = await publish(newer)

        clock.advance(by: .seconds(60))

        #expect(await publish(older) == .refused(RelayReason("replaced: have newer event")))
        #expect(await relay.storedEvents == [newer])
        #expect(try await stored().isEmpty)
    }

    @Test func aCursorReadsPastAnExpiredEventItsSubscriptionLeavesOut() async throws {
        let offer = try event("until noon", tags: [.expiration(clock.date.addingTimeInterval(60))])
        _ = await publish(offer)
        clock.advance(by: .seconds(60))
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox", overlap: .seconds(60))
        let service: any RelayService = relay

        var updates = try await service.subscribe(to: [Filter()], on: nil, id: "inbox", resume: cursor)
            .makeAsyncIterator()

        #expect(await updates.next() == .endOfStoredEvents)
        #expect(cursor.since(for: relayURL, now: clock.date) == offer.createdAt.addingTimeInterval(-60))
    }
}
