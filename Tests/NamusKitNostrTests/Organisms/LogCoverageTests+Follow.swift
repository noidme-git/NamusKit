import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay and a pool log as subscriptions read on with a cursor, as events that have expired are dropped, and
/// as relays are asked to search: counts of relays, and IDs and URLs redacted; never a date a cursor holds, or the
/// words searched for.
extension LogCoverageTests {
    @Test func aRelayLogsHowItsCursorReadsOnWithoutItsDates() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "alice-inbox")
        let note = try makeEvent("alice's note", at: fixedNow.addingTimeInterval(-60))
        var subscriptions: [Subscription] = []
        for (id, limit) in [("alice-quiet", nil), ("alice-full", 1), ("alice-inbox", nil)] as [(String, Int?)] {
            let filter = Filter(kinds: [.textNote], limit: limit)
            subscriptions.append(try await harness.relay.subscribe(to: [filter], id: id, resume: cursor))
            _ = try await socket.nextClientMessage()
        }

        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-quiet"))
        for id in ["alice-full", "alice-inbox"] {
            socket.deliver(.event(subscriptionID: id, note))
            socket.deliver(.endOfStoredEvents(subscriptionID: id))
        }
        for subscription in subscriptions {
            await Self.waitForTheEnd(of: subscription)
        }

        let relay = token(relayURL)
        let category = "nostr.relay"
        expectEntry(.debug, category, "\(token("alice-inbox")) reads on from its cursor")
        expectEntry(.debug, category, "Kept \(token("alice-quiet"))'s cursor where it was: \(relay) sent no event")
        expectEntry(.notice, category, """
            Kept \(token("alice-full"))'s cursor where it was: a filter got as many stored events as \(relay) sends, \
            so older ones may be unsent
            """)
        expectEntry(.debug, category, "Moved \(token("alice-inbox"))'s cursor on to the newest event \(relay) sent")
        expectNothingPersonal(revealing: [note])
        #expect(entries(saying: "1699999940").isEmpty)
    }

    @Test func aRelayLogsTheExpiredEventsItDrops() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        _ = try await socket.nextClientMessage()
        let expired = try makeEvent("alice's offer", tags: [.expiration(fixedNow.addingTimeInterval(-60))])

        socket.deliver(.event(subscriptionID: "alice-inbox", expired))
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)

        let dropped = "Dropped \(token(expired)) on \(token("alice-inbox")): it had expired as it came"
        expectEntry(.debug, "nostr.relay", dropped)
        expectNothingPersonal(revealing: [expired])
    }

    @Test func aPoolLogsTheRelaysItLeavesOutOfASearchButNeverTheWords() async throws {
        let harness = try InformedPool([SearchAndCountTests.searching, SearchAndCountTests.plain], log: log)
        let sockets = try await harness.open()
        let search = Filter(kinds: [.textNote], search: "alice's red bicycle")

        let found = try await harness.pool.subscribe(to: [search], id: "alice-search")
        #expect(try await sockets[0].nextClientMessage() == .request(subscriptionID: "alice-search", filters: [search]))

        expectEntry(.notice, "nostr.pool", "Left 1 of 2 relay(s) out of a search: they don't list NIP-50")
        expectNothingPersonal()
        #expect(entries(saying: "bicycle").isEmpty)
        withExtendedLifetime(found) {}
    }

    /// Returns once `subscription` has had the end of its stored events.
    static func waitForTheEnd(of subscription: Subscription) async {
        for await update in subscription where update == .endOfStoredEvents {
            return
        }
    }
}
