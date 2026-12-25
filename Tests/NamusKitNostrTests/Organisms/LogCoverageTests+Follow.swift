import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay and a pool log as subscriptions read on with a cursor, as events that have expired are dropped, and
/// as relays are asked to search and count: counts of relays and filters, and IDs and URLs redacted; never a date a
/// cursor holds, the words searched for, or a relay's number.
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

    @Test func aRelayLogsAnEndThatWaitsForItsLimitsAndHowItsJudgedOnceTheyCome() async throws {
        let harness = try SlowlyInformedPool(#"{"limitation":{"max_limit":5000}}"#, log: log)
        let socket = try await harness.open()
        let cursor = ReadCursor(store: InMemoryKeyValueStore(), key: "alice-inbox")
        let note = try makeEvent("alice's note", at: fixedNow.addingTimeInterval(-60))
        let subscription = try await harness.pool
            .subscribe(to: [Filter(kinds: [.textNote])], id: "alice-inbox", resume: cursor)
        _ = try await socket.nextClientMessage()

        socket.deliver(.event(subscriptionID: "alice-inbox", note))
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-inbox"))
        await Self.waitForTheEnd(of: subscription)
        await harness.answer()
        _ = await harness.pool.information(for: harness.url)

        let relay = token(harness.url)
        let inbox = token("alice-inbox")
        expectEntry(.debug, "nostr.relay", "Kept \(inbox)'s cursor where it was: \(relay)'s limits aren't read yet")
        expectEntry(.debug, "nostr.relay", "Moved \(inbox)'s cursor on to the newest event \(relay) sent")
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

    @Test func aRelayAndAPoolLogTheirCountsWithoutTheNumbers() async throws {
        let harness = try InformedPool([SearchAndCountTests.counting, SearchAndCountTests.plain], log: log)
        let sockets = try await harness.open()
        let url = harness.relays[0].relay.url
        let clock = harness.relays[0].clock
        let notes = [Filter(kinds: [.textNote])]

        let answered = Task { await harness.pool.count(notes) }
        let answeredID = try await SearchAndCountTests.nextCount(on: sockets[0]).id
        sockets[0].deliver(.count(subscriptionID: answeredID, CountResult(count: 4_321)))
        _ = await answered.value
        sockets[0].deliver(.count(subscriptionID: "alice-count", CountResult(count: 1)))

        let closed = Task { await harness.pool.count(notes) }
        let closedID = try await SearchAndCountTests.nextCount(on: sockets[0]).id
        sockets[0].deliver(.closed(subscriptionID: closedID, reason: RelayReason("unsupported: alice")))
        _ = await closed.value

        let late = Task { await harness.pool.count(notes) }
        let lateID = try await SearchAndCountTests.nextCount(on: sockets[0]).id
        #expect(await eventually { clock.pendingWaits.contains(.seconds(10)) })
        clock.advance(by: .seconds(10))
        _ = await late.value

        let cancelled = Task { await harness.pool.count(notes) }
        let cancelledID = try await SearchAndCountTests.nextCount(on: sockets[0]).id
        cancelled.cancel()
        _ = await cancelled.value

        await harness.relays[0].relay.stop()
        _ = await harness.pool.count(notes)

        let relay = token(url)
        let category = "nostr.relay"
        expectEntry(.info, category, "Counting \(token(answeredID)) on \(relay), with 1 filter(s)")
        expectEntry(.debug, category, "\(relay) answered the count \(token(answeredID))")
        expectEntry(.debug, category, "Ignored a count for \(token("alice-count")), which isn't waiting for one")
        expectEntry(.warning, category, "\(relay) closed the count \(token(closedID)): unsupported")
        expectEntry(.warning, category, "\(relay) didn't answer the count \(token(lateID)) in time")
        expectEntry(.debug, category, "Stopped the count \(token(cancelledID)): its task was cancelled")
        expectEntry(.debug, category, "Didn't count on \(relay): its connection isn't open")
        expectEntry(.notice, "nostr.pool", "Left 1 of 2 relay(s) out of a count: they don't list its NIPs")
        expectEntry(.info, "nostr.pool", "Counted on 1 of 2 relay(s)")
        expectEntry(.info, "nostr.pool", "Counted on 0 of 2 relay(s)")
        expectNothingPersonal()
        #expect(entries(saying: "4321").isEmpty)
    }

    @Test func aRelayLogsACountANoticeEndsWithoutTheNoticesText() async throws {
        let harness = try InformedPool([SearchAndCountTests.counting], log: log)
        let sockets = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        let id = try await SearchAndCountTests.nextCount(on: sockets[0]).id
        sockets[0].deliver(.notice("alice: unknown command"))
        _ = await counting.value

        expectEntry(.warning, "nostr.relay", """
            \(token(harness.urls[0])) sent a notice while the count \(token(id)) waited: taking it as a relay that \
            doesn't count
            """)
        expectNothingPersonal()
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

    @Test func aPoolLogsWhenItGoesOnWithoutARelaysInformation() async throws {
        let harness = try SlowlyInformedPool(SearchAndCountTests.counting, log: log)
        _ = try await harness.open()

        let counting = Task { await harness.pool.count([Filter(kinds: [.textNote])]) }
        #expect(await eventually { harness.poolClock.pendingWaits.contains(.seconds(10)) })
        harness.poolClock.advance(by: .seconds(10))
        _ = await counting.value
        await harness.answer()

        expectEntry(.notice, "nostr.pool", "Went on without the information of 1 of 1 relay(s): it didn't come in time")
        expectNothingPersonal()
    }

    /// Returns once `subscription` has had the end of its stored events.
    static func waitForTheEnd(of subscription: Subscription) async {
        for await update in subscription where update == .endOfStoredEvents {
            return
        }
    }
}
