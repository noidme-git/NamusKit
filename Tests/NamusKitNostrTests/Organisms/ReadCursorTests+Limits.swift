import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// When a pool's relay may have left older events unsent, so the cursor stays where it was: what the relay publishes
/// it sends for a filter without a limit (NIP-11's `default_limit`), read before the subscription goes out.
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

    @Test func aPoolReadingOnAsItStartsWaitsForTheRelaysLimits() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = try SlowlyInformedPool(#"{"limitation":{"max_limit":2}}"#)
        let socket = try await harness.open()

        // The relay's information is still being read as the subscription is made, as at a launch.
        let subscribing = Task {
            try await harness.pool.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        }
        await harness.answer()
        let subscription = try await subscribing.value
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
    }
}
