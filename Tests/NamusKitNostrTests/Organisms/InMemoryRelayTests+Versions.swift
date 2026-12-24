import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// How the in-memory relay keeps versions (NIP-01): of a replaceable kind, the newest for each author; of an
/// addressable kind, the newest for each author and `d` tag; of one date, the lower ID; and of an ephemeral kind, none,
/// passing each to the subscriptions open then.
extension InMemoryRelayTests {
    /// A bookmark list by `key`, a replaceable kind, dated `seconds` after the clock's start.
    func bookmarks(_ content: String, by key: PrivateKey = alice, after seconds: Int) throws -> Event {
        try event(content, by: key, kind: .bookmarks, after: seconds)
    }

    /// A listing with the `d` tag `identifier`, an addressable kind, dated `seconds` after the clock's start.
    func listing(_ identifier: String, _ content: String = "", by key: PrivateKey = alice, after seconds: Int) throws
        -> Event {
        try event(content, by: key, kind: .classifiedListing, tags: [.identifier(identifier)], after: seconds)
    }

    @Test func aReplaceableKindKeepsOnlyEachAuthorsNewestVersion() async throws {
        let first = try bookmarks("first", after: 0)
        let second = try bookmarks("second", after: 10)
        let bobs = try bookmarks("bob's", by: bob, after: 5)

        for event in [first, second, bobs] {
            #expect(await publish(event) == .accepted(RelayReason("")))
        }

        #expect(await relay.storedEvents == [second, bobs])
    }

    @Test func anOlderVersionThatComesAfterANewerOneIsRefusedAsReplaced() async throws {
        let first = try bookmarks("first", after: 0)
        let second = try bookmarks("second", after: 10)
        _ = await publish(second)

        #expect(await publish(first) == .refused(RelayReason("replaced: have newer event")))
        #expect(await relay.storedEvents == [second])
    }

    @Test func anAddressableKindKeepsTheNewestVersionOfEachAddress() async throws {
        let bike = try listing("bike", "first", after: 0)
        let car = try listing("car", after: 5)
        let newerBike = try listing("bike", "second", after: 10)
        let bobsBike = try listing("bike", by: bob, after: 1)
        for event in [bike, car, newerBike, bobsBike] {
            _ = await publish(event)
        }

        #expect(await relay.storedEvents == [newerBike, car, bobsBike])
        #expect(await publish(bike) == .refused(RelayReason("replaced: have newer event")))
    }

    @Test func ofTwoVersionsOfOneDateTheLowerIDStays() async throws {
        let versions = try [listing("bike", "one", after: 0), listing("bike", "two", after: 0)]
            .sorted { $0.id.hexEncodedString() < $1.id.hexEncodedString() }
        let (lower, higher) = (versions[0], versions[1])

        _ = await publish(higher)
        #expect(await publish(lower) == .accepted(RelayReason("")))
        #expect(await relay.storedEvents == [lower])

        let other = InMemoryRelay(url: relayURL, now: { [clock] in clock.date })
        _ = await other.publish(lower, plan: PublishPlan())
        let answer = await other.publish(higher, plan: PublishPlan()).outcomes[relayURL]
        #expect(answer == .refused(RelayReason("replaced: have newer event")))
        #expect(await other.storedEvents == [lower])
    }

    @Test func anEphemeralEventGoesToTheOpenSubscriptionsAndIsntKept() async throws {
        let service: any RelayService = relay
        var updates = try await service.subscribe(to: [Filter()], on: nil, id: "all", resume: nil).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)
        let signal = try event("ring", kind: 21_000)

        #expect(await publish(signal) == .accepted(RelayReason("")))

        #expect(await updates.next() == .event(signal, relay: relayURL))
        #expect(await relay.storedEvents.isEmpty)
        #expect(try await stored().isEmpty)
    }
}
