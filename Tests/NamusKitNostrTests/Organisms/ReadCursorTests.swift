import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Reading on from where a subscription stopped (``ReadCursor``): where each relay is asked from, when the cursor moves
/// on, and that a relaunch, a reconnect and every relay of a pool read on from their own place.
@Suite(.timeLimit(.minutes(1)))
struct ReadCursorTests {
    /// A day before ``fixedNow``: where a relay never read is asked from.
    static let dayBack = fixedNow.addingTimeInterval(-86_400)

    /// A note from ten minutes before ``fixedNow``.
    static func older() throws -> Event {
        try makeEvent("the older note", at: fixedNow.addingTimeInterval(-600))
    }

    /// A note from five minutes before ``fixedNow``.
    static func newer() throws -> Event {
        try makeEvent("the newer note", at: fixedNow.addingTimeInterval(-300))
    }

    /// Half an hour before the newer note: where a relay that sent it is asked from next.
    static let afterNewer = fixedNow.addingTimeInterval(-300 - 1_800)

    /// The filter the tests read, with `since` as a request carries it.
    static func notes(since: Date?, limit: Int? = nil) -> Filter {
        Filter(kinds: [.textNote], since: since, limit: limit)
    }

    // MARK: Where a relay is asked from

    @Test func aRelayNeverReadIsAskedFromTheLongestLookBack() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = RelayHarness()
        let socket = try await harness.open()

        let subscription = try await harness.relay.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)

        let request = try await socket.nextClientMessage()
        #expect(request == .request(subscriptionID: "inbox", filters: [Self.notes(since: Self.dayBack)]))
        withExtendedLifetime(subscription) {}
    }

    @Test func withoutALongestLookBackARelayNeverReadIsAskedForEverything() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox", longestLookBack: nil)
        let harness = RelayHarness()
        let socket = try await harness.open()

        let subscription = try await harness.relay.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)

        let everything = ClientMessage.request(subscriptionID: "inbox", filters: [Self.notes(since: nil)])
        #expect(try await socket.nextClientMessage() == everything)
        withExtendedLifetime(subscription) {}
    }

    @Test func aFiltersOwnLaterSinceStands() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = RelayHarness()
        let socket = try await harness.open()
        let lastHour = fixedNow.addingTimeInterval(-3_600)

        let subscription = try await harness.relay.subscribe(
            to: [Self.notes(since: lastHour), Filter(kinds: [.reaction])],
            id: "inbox",
            resume: cursor
        )

        let expected = [Self.notes(since: lastHour), Filter(kinds: [.reaction], since: Self.dayBack)]
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: expected))
        withExtendedLifetime(subscription) {}
    }

    @Test func theCursorAsksFromTheOverlapBeforeWhereItReadToButNoFurtherBackThanTheLongestLookBack() {
        let store = InMemoryKeyValueStore()
        let cursor = ReadCursor(store: store, key: "inbox", overlap: .seconds(600), longestLookBack: .seconds(7_200))
        let readTo = fixedNow.addingTimeInterval(-3_000)
        cursor.advance(relayURL, to: readTo, now: fixedNow)

        #expect(cursor.since(for: relayURL, now: fixedNow) == readTo.addingTimeInterval(-600))
        #expect(cursor.since(for: otherRelayURL, now: fixedNow) == fixedNow.addingTimeInterval(-7_200))
        let aDayLater = fixedNow.addingTimeInterval(86_400)
        #expect(cursor.since(for: relayURL, now: aDayLater) == aDayLater.addingTimeInterval(-7_200))
    }

    @Test func theCursorNeverMovesBackNorPastTheDevicesDate() {
        let store = InMemoryKeyValueStore()
        let cursor = ReadCursor(store: store, key: "inbox", overlap: .zero)

        cursor.advance(relayURL, to: fixedNow.addingTimeInterval(3_600), now: fixedNow)
        #expect(cursor.since(for: relayURL, now: fixedNow) == fixedNow)
        cursor.advance(relayURL, to: fixedNow.addingTimeInterval(-60), now: fixedNow)
        #expect(cursor.since(for: relayURL, now: fixedNow) == fixedNow)
    }

    @Test func theStoreHoldsOnlyTheSecondEachRelayWasReadTo() throws {
        let store = InMemoryKeyValueStore()
        let cursor = ReadCursor(store: store, key: "inbox")
        cursor.advance(relayURL, to: fixedNow.addingTimeInterval(-0.5), now: fixedNow)
        cursor.advance(otherRelayURL, to: fixedNow.addingTimeInterval(-60), now: fixedNow)

        let kept = try #require(store.load("inbox"))
        let expected = #"{"wss://relay.example.com":1699999999,"wss://relay.example.org":1699999940}"#
        #expect(String(bytes: kept, encoding: .utf8) == expected)
    }

    // MARK: When it moves on

    @Test func itMovesOnOnlyAtTheEndOfStoredEvents() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = RelayHarness()
        let first = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        let fromADayBack = ClientMessage.request(subscriptionID: "inbox", filters: [Self.notes(since: Self.dayBack)])
        #expect(try await first.nextClientMessage() == fromADayBack)
        let (older, newer) = try (Self.older(), Self.newer())

        first.deliver(.event(subscriptionID: "inbox", newer))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: relayURL))
        let second = try await harness.reconnect(after: first)

        #expect(try await second.nextClientMessage() == fromADayBack)
        #expect(cursor.since(for: relayURL, now: fixedNow) == Self.dayBack)
        second.deliver(.event(subscriptionID: "inbox", older))
        second.deliver(.event(subscriptionID: "inbox", newer))
        second.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        #expect(await updates.next() == .event(older, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(cursor.since(for: relayURL, now: fixedNow) == Self.afterNewer)
    }

    @Test func aReconnectAsksFromWhereTheCursorGotTo() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = RelayHarness()
        let first = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        _ = try await first.nextClientMessage()
        let newer = try Self.newer()
        first.deliver(.event(subscriptionID: "inbox", newer))
        first.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)

        let second = try await harness.reconnect(after: first)

        let readingOn = ClientMessage.request(subscriptionID: "inbox", filters: [Self.notes(since: Self.afterNewer)])
        #expect(try await second.nextClientMessage() == readingOn)
    }

    @Test func aRelaunchReadsOnWithTheOverlap() async throws {
        let store = InMemoryKeyValueStore()
        let newer = try Self.newer()
        do {
            let harness = RelayHarness()
            let socket = try await harness.open()
            let cursor = ReadCursor(store: store, key: "inbox")
            let subscription = try await harness.relay
                .subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
            _ = try await socket.nextClientMessage()
            socket.deliver(.event(subscriptionID: "inbox", newer))
            socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
            var updates = subscription.makeAsyncIterator()
            #expect(await updates.next() == .event(newer, relay: relayURL))
            #expect(await updates.next() == .endOfStoredEvents)
            await harness.relay.stop()
        }

        let relaunched = RelayHarness()
        let socket = try await relaunched.open()
        let cursor = ReadCursor(store: store, key: "inbox")
        let subscription = try await relaunched.relay
            .subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)

        let readingOn = ClientMessage.request(subscriptionID: "inbox", filters: [Self.notes(since: Self.afterNewer)])
        #expect(try await socket.nextClientMessage() == readingOn)
        withExtendedLifetime(subscription) {}
    }

    @Test func anEndAfterAFilterGotAllItsLimitLeavesTheCursorWhereItWas() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = RelayHarness()
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(
            to: [Self.notes(since: nil, limit: 2)],
            id: "inbox",
            resume: cursor
        )
        _ = try await socket.nextClientMessage()
        let (older, newer) = try (Self.older(), Self.newer())

        socket.deliver(.event(subscriptionID: "inbox", newer))
        socket.deliver(.event(subscriptionID: "inbox", older))
        socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: relayURL))
        #expect(await updates.next() == .event(older, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)

        #expect(cursor.since(for: relayURL, now: fixedNow) == Self.dayBack)
    }

    @Test func anEndWithFewerEventsThanTheLimitMovesItOn() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = RelayHarness()
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(
            to: [Self.notes(since: nil, limit: 2)],
            id: "inbox",
            resume: cursor
        )
        _ = try await socket.nextClientMessage()
        let newer = try Self.newer()

        socket.deliver(.event(subscriptionID: "inbox", newer))
        socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)

        #expect(cursor.since(for: relayURL, now: fixedNow) == Self.afterNewer)
    }

    @Test func anEndAfterAFilterGotAllThePoolsRelayPublishesLeavesTheCursorWhereItWas() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let harness = try InformedPool([#"{"limitation":{"max_limit":2}}"#])
        let url = harness.urls[0]
        let socket = try await harness.open()[0]
        #expect(await harness.pool.information(for: url)?.limits.maxLimit == 2)
        let subscription = try await harness.pool.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)
        _ = try await socket.nextClientMessage()
        let (older, newer) = try (Self.older(), Self.newer())

        socket.deliver(.event(subscriptionID: "inbox", newer))
        socket.deliver(.event(subscriptionID: "inbox", older))
        socket.deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: url))
        #expect(await updates.next() == .event(older, relay: url))
        #expect(await updates.next() == .endOfStoredEvents)

        #expect(cursor.since(for: url, now: fixedNow) == Self.dayBack)
    }

    // MARK: Pools and the seam

    @Test func eachRelayOfAPoolReadsOnFromItsOwnPlace() async throws {
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox")
        let readTo = fixedNow.addingTimeInterval(-7_200)
        cursor.advance(otherRelayURL, to: readTo, now: fixedNow)
        let harness = PlanHarness()
        let sockets = try await harness.open()

        let subscription = try await harness.pool.subscribe(to: [Self.notes(since: nil)], id: "inbox", resume: cursor)

        let fromTheirPlaces = [Self.dayBack, readTo.addingTimeInterval(-1_800)]
        for (socket, since) in zip(sockets, fromTheirPlaces) {
            let request = ClientMessage.request(subscriptionID: "inbox", filters: [Self.notes(since: since)])
            #expect(try await socket.nextClientMessage() == request)
        }
        let newer = try Self.newer()
        sockets[0].deliver(.event(subscriptionID: "inbox", newer))
        sockets[0].deliver(.endOfStoredEvents(subscriptionID: "inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: relayURL))
        #expect(await eventually { cursor.since(for: relayURL, now: fixedNow) == Self.afterNewer })
        #expect(cursor.since(for: otherRelayURL, now: fixedNow) == readTo.addingTimeInterval(-1_800))
    }

    @Test func aStandInRelayReadsOnFromTheCursorThroughTheSeam() async throws {
        let relay = InMemoryRelay(url: relayURL, now: { fixedNow })
        let (older, newer) = try (Self.older(), Self.newer())
        _ = await relay.publish(older, plan: PublishPlan())
        _ = await relay.publish(newer, plan: PublishPlan())
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "inbox", overlap: .seconds(60))
        cursor.advance(relayURL, to: older.createdAt.addingTimeInterval(120), now: fixedNow)
        let service: any RelayService = relay

        let subscription = try await service
            .subscribe(to: [Self.notes(since: nil)], on: nil, id: "inbox", resume: cursor)

        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(newer, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(cursor.since(for: relayURL, now: fixedNow) == newer.createdAt.addingTimeInterval(-60))
    }
}
