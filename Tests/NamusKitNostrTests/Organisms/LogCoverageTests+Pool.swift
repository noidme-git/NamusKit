import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a pool logs: its relays, its publishes and its merged subscriptions.
extension LogCoverageTests {
    /// Two relays in a pool that writes to the test's log, its date at ``fixedNow``, open, with their sockets. It keeps
    /// no health unless it's given one, so a relay's refusal never leaves it out of the next publish.
    struct LoggedPool {
        let first = RelayHarness(url: relayURL)
        let second = RelayHarness(url: otherRelayURL)
        let clock = ManualClock()
        let pool: RelayPool

        init(
            log: Log,
            configuration: RelayPool.Configuration = RelayPool.Configuration(),
            health: RelayHealthPolicy? = nil
        ) {
            pool = RelayPool(
                relays: [first.relay, second.relay],
                configuration: configuration,
                health: health,
                clock: clock,
                now: { fixedNow },
                log: log
            )
        }

        /// Starts the pool, and returns both relays' sockets once both are open.
        func open() async throws -> [ScriptedSocket] {
            await pool.start()
            var sockets: [ScriptedSocket] = []
            for harness in [first, second] {
                let socket = try await harness.server.nextSocket()
                socket.accept()
                await harness.relay.waitUntil { $0 == .open }
                sockets.append(socket)
            }
            return sockets
        }
    }

    @Test func aPoolLogsItsRelaysAndItsPublishes() async throws {
        let harness = LoggedPool(log: log)
        let sockets = try await harness.open()
        let pool = harness.pool
        let event = try makeEvent("alice's words")
        let publishing = Task { await pool.publish(event, plan: PublishPlan()) }
        for socket in sockets {
            _ = try await socket.nextClientMessage()
        }
        sockets[0].acknowledge(event)
        sockets[1].deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("blocked: alice")))
        _ = await publishing.value

        let refused = try makeEvent("alice's refused words")
        let refusing = Task { await pool.publish(refused, plan: PublishPlan()) }
        for socket in sockets {
            _ = try await socket.nextClientMessage()
            socket.deliver(.eventResult(eventID: refused.id, isAccepted: false, reason: RelayReason("blocked: alice")))
        }
        _ = await refusing.value
        let elsewhere = try #require(URL(string: "wss://alice.example.net"))
        _ = await pool.publish(event, plan: PublishPlan(relays: [elsewhere]))

        let third = RelayHarness(url: elsewhere)
        await pool.add(third.relay)
        await pool.add(third.relay)
        await pool.remove(elsewhere)
        await pool.remove(elsewhere)
        await pool.stop()

        let category = "nostr.pool"
        let net = token(elsewhere)
        expectEntry(.info, category, "Starting 2 relay(s)")
        expectEntry(.info, category, "Published \(token(event)) under its plan to 2 relay(s), 1 accepting: accepted")
        expectEntry(.error, category, "\(token(refused)) under its plan to 2 relay(s), 0 accepting: refused (blocked)")
        expectEntry(.warning, category, "Didn't publish \(token(event)): its plan names no relay of the pool")
        expectEntry(.notice, category, "Added the relay \(net)")
        expectEntry(.notice, category, "Replaced the relay \(net)")
        expectEntry(.notice, category, "Removed the relay \(net)")
        expectEntry(.debug, category, "No relay \(net) to remove")
        expectEntry(.info, category, "Stopping 2 relay(s)")
        expectNothingPersonal(revealing: [event, refused])
    }

    @Test func aPoolLogsItsMergedSubscriptions() async throws {
        let harness = LoggedPool(log: log)
        let sockets = try await harness.open()
        let pool = harness.pool
        await #expect(throws: NostrError.invalidSubscriptionID) { try await pool.subscribe(to: [Filter()], id: "") }
        let subscription = try await pool.subscribe(to: [Filter()], id: "alice-merged")
        _ = try await pool.subscribe(to: [Filter()], on: [], id: "alice-nowhere")
        let event = try makeEvent("alice's words")
        for socket in sockets {
            _ = try await socket.nextClientMessage()
            socket.deliver(.event(subscriptionID: "alice-merged", event))
        }
        sockets[0].deliver(.endOfStoredEvents(subscriptionID: "alice-merged"))
        #expect(await eventually { sink.entries.contains { $0.message.hasPrefix("Dropped a copy of an event") } })
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))
        #expect(await eventually { sink.entries.contains { $0.message.hasPrefix("Not every relay") } })
        let replaced = try await pool.subscribe(to: [Filter()], id: "alice-merged")
        await pool.unsubscribe(subscription)
        await pool.unsubscribe(replaced)

        let category = "nostr.pool"
        let merged = token("alice-merged")
        expectEntry(.warning, category, "Refused a subscription whose ID is empty or too long")
        expectEntry(.info, category, "Subscribing \(merged) on 2 relay(s), with 1 filter(s)")
        expectEntry(.warning, category, "Subscribed \(token("alice-nowhere")) on no relay: it ends at once")
        expectEntry(.debug, category, "Dropped a copy of an event another relay delivered")
        expectEntry(.notice, category, "Not every relay sent the end of stored events within 10.0 seconds")
        expectEntry(.debug, category, "Replaced the merged subscription \(merged)")
        expectEntry(.debug, category, "\(merged) is closed already, or was replaced")
        expectEntry(.info, category, "Unsubscribing \(merged)")
        expectNothingPersonal(revealing: [event])
    }

    @Test func aPoolLogsTheSubscriptionsItClosesOnARelayThatLeaves() async throws {
        let harness = LoggedPool(log: log)
        let sockets = try await harness.open()
        let subscription = try await harness.pool.subscribe(to: [Filter()], id: "alice-merged")
        for socket in sockets {
            _ = try await socket.nextClientMessage()
        }

        await harness.pool.remove(otherRelayURL)
        await harness.pool.unsubscribe(subscription)

        let leaving = token(otherRelayURL)
        expectEntry(.notice, "nostr.pool", "Removed the relay \(leaving)")
        expectEntry(.debug, "nostr.pool", "Closing 1 subscription(s) on \(leaving), which left the pool")
        expectNothingPersonal()
    }

    @Test func aMergedSubscriptionsReaderThatFallsBehindIsLoggedOnceUntilItCatchesUp() async throws {
        let harness = LoggedPool(log: log, configuration: RelayPool.Configuration(updateQueueCapacity: 1))
        let sockets = try await harness.open()
        let subscription = try await harness.pool.subscribe(to: [Filter()], id: "alice-merged")
        for socket in sockets {
            _ = try await socket.nextClientMessage()
        }
        let events = try (1...4).map { try makeEvent("alice's words \($0)") }
        for event in events.prefix(3) {
            sockets[0].deliver(.event(subscriptionID: "alice-merged", event))
        }
        #expect(await eventually { sink.entries.contains { $0.message.contains("dropping its oldest updates") } })
        var updates = subscription.makeAsyncIterator()
        _ = await updates.next()
        sockets[0].deliver(.event(subscriptionID: "alice-merged", events[3]))
        #expect(await eventually { sink.entries.contains { $0.message.contains("fell behind and lost") } })

        let category = "nostr.pool"
        expectEntry(.warning, category, "A merged subscription's reader fell behind; dropping its oldest updates")
        expectEntry(.warning, category, "A merged subscription's reader fell behind and lost")
        expectNothingPersonal(revealing: events)
    }
}
