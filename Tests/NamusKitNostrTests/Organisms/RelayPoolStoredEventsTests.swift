import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A merged subscription's own time limit for the end of stored events: with none, the end waits for every relay
/// however long, past the pool's limit, and one the pool's health rests too, so code that writes over what the relays
/// hold has seen each relay's copy.
@Suite(.timeLimit(.minutes(1)))
struct RelayPoolStoredEventsTests {
    /// Two relays, each on its own scripted server, in a pool whose own limit sends the end of stored events at once.
    /// The pool keeps their health on its clock, which doesn't move, so a relay it rests rests for the whole test.
    private struct Harness {
        let first = RelayHarness(url: relayURL)
        let second = RelayHarness(url: otherRelayURL)
        let clock = ManualClock()
        let pool: RelayPool

        init() {
            pool = RelayPool(
                relays: [first.relay, second.relay],
                configuration: RelayPool.Configuration(storedEventsTimeout: .zero),
                clock: clock,
                now: { fixedNow }
            )
        }

        /// Starts the pool, and gives both relays' sockets, in its order, once each is open.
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

        /// Rests the second relay, as the pool's health does after three writes in a row it answers with `error:`,
        /// the first taking each.
        func restSecond(on sockets: [ScriptedSocket]) async throws {
            for note in ["one", "two", "three"] {
                let event = try makeEvent(note)
                let publishing = Task { [pool] in await pool.publish(event, plan: PublishPlan()) }
                for (socket, answer) in zip(sockets, ["", "error: the disk is full"]) {
                    #expect(try await socket.nextClientMessage() == .event(event))
                    let reason = RelayReason(answer)
                    socket.deliver(.eventResult(eventID: event.id, isAccepted: answer.isEmpty, reason: reason))
                }
                _ = await publishing.value
            }
            let health = try #require(pool.health)
            #expect(await health.state(of: otherRelayURL).restingUntil == fixedNow.addingTimeInterval(60))
        }

        /// Subscribes with no time limit as `id`, on both relays, open on `sockets`.
        func subscribe(_ id: String, on sockets: [ScriptedSocket]) async throws -> Subscribed {
            let subscription = try await pool.subscribe(to: [Filter()], id: id, storedEventsTimeout: nil)
            for socket in sockets {
                _ = try await socket.nextClientMessage()
            }
            return Subscribed(
                pool: pool,
                relays: [first.relay, second.relay],
                first: sockets[0],
                second: sockets[1],
                updates: subscription.makeAsyncIterator()
            )
        }

        /// Starts the pool, and subscribes with no time limit as `id`.
        func subscribed(_ id: String) async throws -> Subscribed {
            try await subscribe(id, on: open())
        }
    }

    /// A subscription with no time limit: its pool and both relays, kept while the test reads, so a relay that leaves
    /// the pool lives on as an app's would; both relays' sockets, each once it has the request; and the updates.
    private struct Subscribed {
        let pool: RelayPool
        let relays: [Relay]
        let first: ScriptedSocket
        let second: ScriptedSocket
        var updates: Subscription.AsyncIterator
    }

    @Test("With no time limit, the end of stored events waits for every relay, though the pool's own limit passed")
    func noTimeLimitWaitsForEveryRelay() async throws {
        var subscribed = try await Harness().subscribed("lists")

        subscribed.first.deliver(.endOfStoredEvents(subscriptionID: "lists"))
        let stored = try makeEvent("stored on the slow relay")
        subscribed.second.deliver(.event(subscriptionID: "lists", stored))
        #expect(await subscribed.updates.next() == .event(stored, relay: otherRelayURL))

        subscribed.second.deliver(.endOfStoredEvents(subscriptionID: "lists"))
        #expect(await subscribed.updates.next() == .endOfStoredEvents)
    }

    @Test("With no time limit, the end of stored events waits for a relay the pool's health says rests")
    func noTimeLimitWaitsForARestingRelay() async throws {
        let harness = Harness()
        let sockets = try await harness.open()
        try await harness.restSecond(on: sockets)
        var subscribed = try await harness.subscribe("lists", on: sockets)

        // An event the first relay sends after its end comes after the merge has taken that end.
        subscribed.first.deliver(.endOfStoredEvents(subscriptionID: "lists"))
        let new = try makeEvent("new on the first relay")
        subscribed.first.deliver(.event(subscriptionID: "lists", new))
        #expect(await subscribed.updates.next() == .event(new, relay: relayURL))

        subscribed.second.deliver(.endOfStoredEvents(subscriptionID: "lists"))
        #expect(await subscribed.updates.next() == .endOfStoredEvents)
    }

    @Test("With no time limit, a relay that closes the subscription has answered, and the end comes with the others'")
    func aClosingRelayHasAnswered() async throws {
        var subscribed = try await Harness().subscribed("lists")

        let reason = RelayReason("rate-limited: slow down")
        subscribed.second.deliver(.closed(subscriptionID: "lists", reason: reason))
        #expect(await subscribed.updates.next() == .closed(reason, relay: otherRelayURL))
        let stored = try makeEvent("stored")
        subscribed.first.deliver(.event(subscriptionID: "lists", stored))
        #expect(await subscribed.updates.next() == .event(stored, relay: relayURL))

        subscribed.first.deliver(.endOfStoredEvents(subscriptionID: "lists"))
        #expect(await subscribed.updates.next() == .endOfStoredEvents)
    }

    @Test("With no time limit, a relay removed before it answers has closed, and the end comes with the others'")
    func aRemovedRelayHasClosed() async throws {
        var subscribed = try await Harness().subscribed("lists")

        subscribed.first.deliver(.endOfStoredEvents(subscriptionID: "lists"))
        await subscribed.pool.remove(otherRelayURL)

        #expect(await subscribed.updates.next() == .closed(SubscriptionMerge.leftThePool, relay: otherRelayURL))
        #expect(await subscribed.updates.next() == .endOfStoredEvents)
    }

    @Test("With no time limit, a relay replaced in the pool has closed, and the end comes with the others'")
    func aReplacedRelayHasClosed() async throws {
        var subscribed = try await Harness().subscribed("lists")

        await subscribed.pool.add(RelayHarness(url: otherRelayURL).relay)
        #expect(await subscribed.updates.next() == .closed(SubscriptionMerge.leftThePool, relay: otherRelayURL))

        subscribed.first.deliver(.endOfStoredEvents(subscriptionID: "lists"))
        #expect(await subscribed.updates.next() == .endOfStoredEvents)
    }

    @Test("The pool's own limit still ends the stored events of a subscription made without a limit of its own")
    func thePoolsLimitStillHolds() async throws {
        let harness = Harness()
        _ = try await harness.subscribed("other")
        let subscription = try await harness.pool.subscribe(to: [Filter()], id: "notes")
        var updates = subscription.makeAsyncIterator()

        #expect(await updates.next() == .endOfStoredEvents)
    }
}
