import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Two relays, each on its own scripted server, in one pool with a clock of its own, its date at ``fixedNow``.
private struct PoolHarness {
    let first = RelayHarness(url: relayURL)
    let second = RelayHarness(url: otherRelayURL)
    let clock = ManualClock()
    let pool: RelayPool

    init() {
        pool = RelayPool(relays: [first.relay, second.relay], clock: clock, now: { fixedNow })
    }

    /// Starts the pool, and returns both relays' sockets once both are open.
    func open() async throws -> (ScriptedSocket, ScriptedSocket) {
        await pool.start()
        var sockets: [ScriptedSocket] = []
        for harness in [first, second] {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.relay.waitUntil { $0 == .open }
            sockets.append(socket)
        }
        return (sockets[0], sockets[1])
    }
}

@Suite(.timeLimit(.minutes(1)))
struct RelayPoolTests {
    @Test func aPublishCollectsEachRelaysAnswer() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.pool.publish(event, plan: PublishPlan()) }
        #expect(try await first.nextClientMessage() == .event(event))
        #expect(try await second.nextClientMessage() == .event(event))
        first.acknowledge(event)
        second.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("rate-limited: wait")))

        let outcomes = await publishing.value.outcomes
        #expect(outcomes == [
            relayURL: .accepted(RelayReason("")),
            otherRelayURL: .refused(RelayReason("rate-limited: wait"))
        ])
    }

    @Test func aPublishGoesOnlyToTheChosenRelays() async throws {
        let harness = PoolHarness()
        let (first, _) = try await harness.open()
        let event = try makeEvent()
        let unknown = URL(string: "wss://unknown.example.com")!

        let publishing = Task { await harness.pool.publish(event, plan: PublishPlan(relays: [relayURL, unknown])) }
        #expect(try await first.nextClientMessage() == .event(event))
        first.acknowledge(event)

        #expect(await publishing.value.outcomes == [relayURL: .accepted(RelayReason(""))])
        #expect(harness.second.relay.session.withState { $0.unanswered.isEmpty })
    }

    @Test func aRelayThatDoesntAnswerTimesOutWithoutHoldingUpTheOthers() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.pool.publish(event, plan: PublishPlan()) }
        #expect(try await first.nextClientMessage() == .event(event))
        #expect(try await second.nextClientMessage() == .event(event))
        first.acknowledge(event)
        #expect(await eventually { harness.second.clock.pendingWaits.contains(.seconds(10)) })
        harness.second.clock.advance(by: .seconds(10))

        let outcomes = await publishing.value.outcomes
        #expect(outcomes == [relayURL: .accepted(RelayReason("")), otherRelayURL: .timedOut])
    }

    @Test func aSubscriptionDeliversEachEventOnceWhicheverRelaySendsIt() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let filter = Filter(kinds: [.textNote])
        let subscription = try await harness.pool.subscribe(to: [filter], id: "notes")
        #expect(try await first.nextClientMessage() == .request(subscriptionID: "notes", filters: [filter]))
        #expect(try await second.nextClientMessage() == .request(subscriptionID: "notes", filters: [filter]))
        var updates = subscription.makeAsyncIterator()

        let shared = try makeEvent("shared")
        first.deliver(.event(subscriptionID: "notes", shared))
        #expect(await updates.next() == .event(shared, relay: relayURL))

        second.deliver(.event(subscriptionID: "notes", shared))
        first.deliver(.endOfStoredEvents(subscriptionID: "notes"))
        let fresh = try makeEvent("fresh")
        second.deliver(.event(subscriptionID: "notes", fresh))
        #expect(await updates.next() == .event(fresh, relay: otherRelayURL))

        second.deliver(.endOfStoredEvents(subscriptionID: "notes"))
        #expect(await updates.next() == .endOfStoredEvents)
    }

    @Test func theEndOfStoredEventsComesAfterTheTimeoutWhenARelayIsSilent() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let subscription = try await harness.pool.subscribe(to: [Filter()], id: "all")
        _ = try await first.nextClientMessage()
        _ = try await second.nextClientMessage()
        var updates = subscription.makeAsyncIterator()

        first.deliver(.endOfStoredEvents(subscriptionID: "all"))
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(10)] })
        harness.clock.advance(by: .seconds(10))
        #expect(await updates.next() == .endOfStoredEvents)

        // The silent relay's answer, when it comes, doesn't repeat it.
        second.deliver(.endOfStoredEvents(subscriptionID: "all"))
        let late = try makeEvent()
        second.deliver(.event(subscriptionID: "all", late))
        #expect(await updates.next() == .event(late, relay: otherRelayURL))
    }

    @Test func aRelayThatClosesTheSubscriptionCountsAsAnsweredAndTheOthersGoOn() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let subscription = try await harness.pool.subscribe(to: [Filter()], id: "all")
        _ = try await first.nextClientMessage()
        _ = try await second.nextClientMessage()
        var updates = subscription.makeAsyncIterator()

        second.deliver(.closed(subscriptionID: "all", reason: RelayReason("restricted: members only")))
        #expect(await updates.next() == .closed(RelayReason("restricted: members only"), relay: otherRelayURL))
        first.deliver(.endOfStoredEvents(subscriptionID: "all"))
        #expect(await updates.next() == .endOfStoredEvents)
        let event = try makeEvent()
        first.deliver(.event(subscriptionID: "all", event))
        #expect(await updates.next() == .event(event, relay: relayURL))
    }

    @Test func theSubscriptionEndsWhenEveryRelayHasClosedIt() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let subscription = try await harness.pool.subscribe(to: [Filter()], id: "all")
        _ = try await first.nextClientMessage()
        _ = try await second.nextClientMessage()

        first.deliver(.closed(subscriptionID: "all", reason: RelayReason("error: shutting down")))
        second.deliver(.closed(subscriptionID: "all", reason: RelayReason("error: shutting down")))

        var updates = subscription.makeAsyncIterator()
        var received: [SubscriptionUpdate] = []
        while let update = await updates.next() {
            received.append(update)
        }
        #expect(received.count == 3)
        #expect(received.contains(.endOfStoredEvents))
    }

    @Test func unsubscribingClosesItOnEveryRelay() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let subscription = try await harness.pool.subscribe(to: [Filter()], id: "all")
        _ = try await first.nextClientMessage()
        _ = try await second.nextClientMessage()

        await harness.pool.unsubscribe(subscription)
        #expect(try await first.nextClientMessage() == .close(subscriptionID: "all"))
        #expect(try await second.nextClientMessage() == .close(subscriptionID: "all"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == nil)
    }

    @Test func aPoolWithoutRelaysEndsItsSubscriptionsAtOnce() async throws {
        let pool = RelayPool(clock: ManualClock())
        var updates = try await pool.subscribe(to: [Filter()]).makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(await updates.next() == nil)
        #expect(await pool.publish(try makeEvent(), plan: PublishPlan()).outcomes.isEmpty)
    }

    @Test func relaysAreKeptOnePerURL() async {
        let first = RelayHarness(url: relayURL)
        let duplicate = RelayHarness(url: relayURL)
        let other = RelayHarness(url: otherRelayURL)
        let pool = RelayPool(relays: [first.relay, duplicate.relay], clock: ManualClock())

        #expect(await pool.relays.map(\.url) == [relayURL])
        #expect(await pool.relay(for: relayURL) === duplicate.relay)

        await pool.add(other.relay)
        #expect(await pool.relays.map(\.url) == [relayURL, otherRelayURL])
        await pool.remove(relayURL)
        #expect(await pool.relays.map(\.url) == [otherRelayURL])
        #expect(await pool.relay(for: relayURL) == nil)
    }

    @Test func twoAddsOfOneURLAtOnceLeaveOneRelay() async {
        let pool = RelayPool(relays: [RelayHarness(url: relayURL).relay], clock: ManualClock())
        let first = RelayHarness(url: relayURL)
        let second = RelayHarness(url: relayURL)

        async let addingFirst: Void = pool.add(first.relay)
        async let addingSecond: Void = pool.add(second.relay)
        _ = await (addingFirst, addingSecond)

        #expect(await pool.relays.count == 1)
    }

    @Test func twoSubscribesWithOneIDAtOnceLeaveOneWholeSubscription() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()

        async let subscribingFirst = harness.pool.subscribe(to: [Filter()], id: "same")
        async let subscribingSecond = harness.pool.subscribe(to: [Filter()], id: "same")
        let subscriptions = try await [subscribingFirst, subscribingSecond]
        for _ in 0..<2 {
            _ = try await first.nextClientMessage()
            _ = try await second.nextClientMessage()
        }

        // The one made last is open on both relays; the other has ended.
        let one = try makeEvent("one")
        let two = try makeEvent("two")
        first.deliver(.event(subscriptionID: "same", one))
        second.deliver(.event(subscriptionID: "same", two))
        var live: [SubscriptionUpdate] = []
        var endedCount = 0
        for subscription in subscriptions {
            var updates = subscription.makeAsyncIterator()
            guard let update = await updates.next() else {
                endedCount += 1
                continue
            }
            live = [update, await updates.next()].compactMap { $0 }
        }
        #expect(endedCount == 1)
        #expect(Set(live) == [.event(one, relay: relayURL), .event(two, relay: otherRelayURL)])
    }

    @Test func aRelayAddedToAStartedPoolStarts() async throws {
        let pool = RelayPool(clock: ManualClock())
        await pool.start()
        let harness = RelayHarness()
        await pool.add(harness.relay)

        let socket = try await harness.server.nextSocket()
        socket.accept()
        await harness.relay.waitUntil { $0 == .open }
    }
}

/// The deprecated `publish(_:to:)`, kept for one minor as a forwarder over `publish(_:plan:)`: its dictionary of each
/// relay's answer, through a plan of the relays it names.
extension RelayPoolTests {
    @available(*, deprecated, message: "It checks publish(_:to:), which forwards to publish(_:plan:) for one minor")
    @Test func theDeprecatedPublishKeepsItsDictionaryOfEachRelaysAnswer() async throws {
        let harness = PoolHarness()
        let (first, second) = try await harness.open()
        let event = try makeEvent()
        let unknown = try #require(URL(string: "wss://unknown.example.com"))

        let publishing = Task { await harness.pool.publish(event, to: [relayURL, otherRelayURL, unknown]) }
        #expect(try await first.nextClientMessage() == .event(event))
        #expect(try await second.nextClientMessage() == .event(event))
        first.acknowledge(event)
        second.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("blocked: not here")))

        #expect(await publishing.value == [
            relayURL: .accepted(RelayReason("")),
            otherRelayURL: .refused(RelayReason("blocked: not here"))
        ])
    }

    @available(*, deprecated, message: "It checks publish(_:to:), which forwards to publish(_:plan:) for one minor")
    @Test func theDeprecatedPublishSendsNoEventAPlanWouldnt() async throws {
        // The relay never starts, so an event sent to it fails at once, and one that isn't sent has no answer.
        let pool = RelayPool(relays: [RelayHarness(url: relayURL).relay], clock: ManualClock(), now: { fixedNow })
        let expired = try makeEvent(tags: [.expiration(fixedNow.addingTimeInterval(-60))])

        #expect(await pool.publish(expired).isEmpty)
        #expect(await pool.publish(try makeEvent()) == [relayURL: .failed(.stopped)])
    }
}
