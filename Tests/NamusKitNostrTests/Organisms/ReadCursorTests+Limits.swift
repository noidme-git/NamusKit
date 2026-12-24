import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// When a pool's relay may have left older events unsent, so the cursor stays where it was: what the relay publishes
/// it sends for a filter without a limit (NIP-11's `default_limit`), as the pool has read it when the end comes, or
/// once it has, for an end that comes first, or once a pool has, for a relay its pool lets go first; no request waits
/// for it.
extension ReadCursorTests {
    @Test func anEndAfterALimitlessFilterGotTheRelaysDefaultLimitLeavesTheCursorWhereItWas() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = try InformedPool([#"{"limitation":{"max_limit":5000,"default_limit":2}}"#])
        let url = harness.urls[0]
        let socket = try await harness.open()[0]
        #expect(await harness.pool.information(for: url)?.limits.maxLimit == 5_000)
        let subscription = try await harness.pool.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        _ = try await socket.nextClientMessage()
        let (older, newer) = try (Self.older(), Self.newer())

        // The relay holds a third, older note, but sends a filter without a limit only its default limit, 2.
        socket.deliver(.event(subscriptionID: "inbox", newer))
        socket.deliver(.event(subscriptionID: "inbox", older))
        socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: url))
        #expect(await updates.next() == .event(older, relay: url))
        #expect(await updates.next() == .endOfStoredEvents)

        #expect(cursor.since(for: url, now: fixedNow) == Self.dayBack)
    }

    @Test func aResumedSubscribeSendsEveryRelayItsRequestWithoutWaitingForAnyRelaysInformation() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = try SlowlyInformedPool(
            #"{"limitation":{"max_limit":2}}"#,
            beside: [#"{"limitation":{"max_limit":5000}}"#]
        )
        let sockets = try await harness.openAll()

        // One relay's information is still being read, as when its endpoint never answers.
        let subscription = try await harness.pool.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)

        let request = ClientMessage.request(subscriptionID: "inbox", filters: [Self.notes(since: Self.dayBack)])
        for socket in sockets {
            #expect(try await socket.nextClientMessage() == request)
        }
        await harness.answer()
        withExtendedLifetime(subscription) {}
    }

    @Test func anEndBeforeThePoolHasReadTheRelaysLimitsKeepsTheCursorThenKeepsToThem() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = try SlowlyInformedPool(#"{"limitation":{"max_limit":2}}"#)
        let socket = try await harness.open()

        // The relay sends all it has before the pool has read its limits, as it can at a launch.
        let subscription = try await harness.pool.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        _ = try await socket.nextClientMessage()
        let (older, newer) = try (Self.older(), Self.newer())
        socket.deliver(.event(subscriptionID: "inbox", newer))
        socket.deliver(.event(subscriptionID: "inbox", older))
        socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: harness.url))
        #expect(await updates.next() == .event(older, relay: harness.url))
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(cursor.since(for: harness.url, now: fixedNow) == Self.dayBack)

        // Its limits say it sends 2 events at most, so it may hold older ones it hasn't sent.
        await harness.answer()
        _ = await harness.pool.information(for: harness.url)
        #expect(cursor.since(for: harness.url, now: fixedNow) == Self.dayBack)
    }

    @Test func anEndBeforeThePoolHasReadTheRelaysLimitsMovesTheCursorOnOnceTheyShowItSentAll() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = try SlowlyInformedPool(#"{"limitation":{"max_limit":5000}}"#)
        let socket = try await harness.open()

        let subscription = try await harness.pool.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        _ = try await socket.nextClientMessage()
        let newer = try Self.newer()
        socket.deliver(.event(subscriptionID: "inbox", newer))
        socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: harness.url))
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(cursor.since(for: harness.url, now: fixedNow) == Self.dayBack)

        await harness.answer()
        _ = await harness.pool.information(for: harness.url)
        #expect(cursor.since(for: harness.url, now: fixedNow) == Self.afterNewer)
        let next = try await harness.relay.reconnect(after: socket)
        let fromThere = ClientMessage.request(subscriptionID: "inbox", filters: [Self.notes(since: Self.afterNewer)])
        #expect(try await next.nextClientMessage() == fromThere)
    }

    @Test func aRelayItsPoolLetsGoBeforeReadingItsLimitsKeepsItsCursorUntilAPoolReadsThem() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = try SlowlyInformedPool(#"{"limitation":{"max_limit":5000}}"#)
        _ = try await harness.open()
        await harness.stubClock.waitForStartedSleeps(count: 1)
        await harness.pool.remove(harness.url)

        // On its own, the relay sends all it has: the limits it keeps to aren't read yet, so the cursor stays.
        let relay = harness.relay.relay
        let socket = try await harness.relay.open()
        let subscription = try await relay.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        _ = try await socket.nextClientMessage()
        let newer = try Self.newer()
        socket.deliver(.event(subscriptionID: "inbox", newer))
        socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: harness.url))
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(cursor.since(for: harness.url, now: fixedNow) == Self.dayBack)

        // A pool that reads them, 5000 events at most, shows the relay sent all it has.
        let fetcher = RelayInformationFetcher(route: harness.stub.makeRoute(), clock: ManualClock(), now: { fixedNow })
        let pool = RelayPool(relays: [relay], information: fetcher, clock: ManualClock(), now: { fixedNow })
        await pool.start()
        await harness.stubClock.waitForStartedSleeps(count: 2)
        harness.stubClock.advance(by: harness.delay)
        _ = await pool.information(for: harness.url)
        #expect(cursor.since(for: harness.url, now: fixedNow) == Self.afterNewer)
    }
}
