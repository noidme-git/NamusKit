import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

@Suite(.timeLimit(.minutes(1)))
struct RelayTests {
    // MARK: - Publishing

    @Test func aPublishReturnsTheRelaysAcceptance() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.relay.publish(event) }
        #expect(try await socket.nextClientMessage() == .event(event))
        socket.acknowledge(event, message: "duplicate: already have it")

        let outcome = await publishing.value
        #expect(outcome == .accepted(RelayReason("duplicate: already have it")))
        #expect(outcome.isAccepted)
    }

    @Test func aRefusalComesBackWithItsCode() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("rate-limited: slow down")
        socket.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: refusal))

        guard case .refused(let reason) = await publishing.value else {
            Issue.record("Expected a refusal")
            return
        }
        #expect(reason.code == .rateLimited)
    }

    @Test func aRelayThatDoesntAnswerTimesOut() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))

        #expect(await publishing.value == .timedOut)
    }

    @Test func aRelayThatIsntStartedFailsAtOnce() async throws {
        let harness = RelayHarness()
        #expect(await harness.relay.publish(try makeEvent()) == .failed(.stopped))
    }

    @Test func anEventWrittenBeforeADropGoesAgainOnTheNextSocket() async throws {
        let harness = RelayHarness()
        let first = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.relay.publish(event) }
        #expect(try await first.nextClientMessage() == .event(event))
        #expect(await eventually { harness.relay.session.withState { $0.unanswered[event.id] != nil } })

        let second = try await harness.reconnect(after: first)
        #expect(try await second.nextClientMessage() == .event(event))
        second.acknowledge(event)
        #expect(await publishing.value == .accepted(RelayReason("")))
        #expect(harness.relay.session.withState { $0.unanswered.isEmpty })
    }

    @Test func stoppingEndsThePublishesWaitingForAnAnswer() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        await harness.relay.stop()

        #expect(await publishing.value == .failed(.stopped))
    }

    @Test func aCancelledPublishEnds() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        publishing.cancel()

        #expect(await publishing.value == .failed(.cancelled))
    }

    // MARK: - Subscribing

    @Test func aSubscriptionDeliversMatchingEventsOnceAndTheEndOfStoredEventsOnce() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let filter = Filter(kinds: [.textNote])
        let subscription = try await harness.relay.subscribe(to: [filter], id: "notes")
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "notes", filters: [filter]))

        let first = try makeEvent("first")
        let reaction = try makeEvent("+", kind: .reaction)
        let second = try makeEvent("second")
        socket.deliver(.event(subscriptionID: "notes", first))
        socket.deliver(.event(subscriptionID: "notes", first))
        socket.deliver(.event(subscriptionID: "notes", reaction))
        socket.deliver(.event(subscriptionID: "other", second))
        socket.deliver(.endOfStoredEvents(subscriptionID: "notes"))
        socket.deliver(.endOfStoredEvents(subscriptionID: "notes"))
        socket.deliver(.event(subscriptionID: "notes", second))

        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(first, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)
        #expect(await updates.next() == .event(second, relay: relayURL))
    }

    @Test func anEventThatIsntAuthenticIsDropped() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()

        let event = try makeEvent("hello")
        let forged = event.jsonText.replacingOccurrences(of: #""hello""#, with: #""bye""#)
        socket.deliver(.text(#"["EVENT","all",\#(forged)]"#))
        socket.deliver(.text("not a message"))
        socket.deliver(.event(subscriptionID: "all", event))

        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(event, relay: relayURL))
    }

    @Test func subscriptionsAreRestoredOnEveryNewSocket() async throws {
        let harness = RelayHarness()
        let first = try await harness.open()
        let filter = Filter(authors: [alice.publicKey])
        let subscription = try await harness.relay.subscribe(to: [filter], id: "alice")
        _ = try await first.nextClientMessage()

        let second = try await harness.reconnect(after: first)
        #expect(try await second.nextClientMessage() == .request(subscriptionID: "alice", filters: [filter]))

        // The relay sends its stored events again; they're delivered once.
        let event = try makeEvent()
        second.deliver(.event(subscriptionID: "alice", event))
        second.deliver(.event(subscriptionID: "alice", event))
        second.deliver(.endOfStoredEvents(subscriptionID: "alice"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(event, relay: relayURL))
        #expect(await updates.next() == .endOfStoredEvents)
    }

    @Test func aSubscriptionMadeBeforeStartingGoesOutWhenTheSocketOpens() async throws {
        let harness = RelayHarness()
        // Kept to the end: a dropped subscription is cancelled, and would go out as a CLOSE instead.
        let subscription = try await harness.relay.subscribe(to: [Filter(kinds: [.metadata])], id: "early")
        let socket = try await harness.open()
        #expect(try await socket.nextClientMessage()
            == .request(subscriptionID: "early", filters: [Filter(kinds: [.metadata])]))
        withExtendedLifetime(subscription) {}
    }

    @Test func unsubscribingClosesItOnTheRelayAndEndsTheSequence() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()

        await harness.relay.unsubscribe(subscription)
        #expect(try await socket.nextClientMessage() == .close(subscriptionID: "all"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == nil)
        #expect(harness.relay.session.withState { $0.requests.isEmpty })
    }

    @Test func cancellingTheReaderClosesTheSubscription() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()

        let reading = Task {
            for await _ in subscription {}
        }
        reading.cancel()
        #expect(try await socket.nextClientMessage() == .close(subscriptionID: "all"))
    }

    @Test func aSubscriptionTheRelayClosesEndsAndIsntRestored() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()

        socket.deliver(.closed(subscriptionID: "all", reason: RelayReason("error: too many subscriptions")))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(RelayReason("error: too many subscriptions"), relay: relayURL))
        #expect(await updates.next() == nil)
        #expect(harness.relay.session.withState { $0.requests.isEmpty })
    }

    @Test func subscribingAgainWithTheSameIDReplacesTheSubscription() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let old = try await harness.relay.subscribe(to: [Filter(kinds: [.textNote])], id: "feed")
        _ = try await socket.nextClientMessage()
        let new = try await harness.relay.subscribe(to: [Filter(kinds: [.reaction])], id: "feed")
        #expect(try await socket.nextClientMessage()
            == .request(subscriptionID: "feed", filters: [Filter(kinds: [.reaction])]))

        var oldUpdates = old.makeAsyncIterator()
        #expect(await oldUpdates.next() == nil)
        let reaction = try makeEvent("+", kind: .reaction)
        socket.deliver(.event(subscriptionID: "feed", reaction))
        var newUpdates = new.makeAsyncIterator()
        #expect(await newUpdates.next() == .event(reaction, relay: relayURL))
    }

    @Test(arguments: ["", String(repeating: "x", count: 65)])
    func aSubscriptionIDMustBeValid(id: String) async {
        let harness = RelayHarness()
        await #expect(throws: NostrError.invalidSubscriptionID) {
            try await harness.relay.subscribe(to: [Filter()], id: id)
        }
    }

    @Test func noticesReachTheApp() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        socket.deliver(.notice("maintenance at noon"))

        var notices = harness.relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "maintenance at noon")
    }
}
