import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// How long a refusal for want of credentials waits for the relay: for its challenge, or for its verdicts.
@Suite(.timeLimit(.minutes(1)))
struct RelayCredentialTimeoutTests {
    @Test func aRefusalWithNoChallengeIsFinalOnceTheCredentialTimeoutPasses() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()
        let event = try makeEvent()
        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()

        let refusal = RelayReason("auth-required: log in")
        socket.deliver(.closed(subscriptionID: "all", reason: refusal))
        socket.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: refusal))
        // The event's refusal comes after the subscription's, so once it's held both are. Then the publish's timeout
        // and the challenge's deadline, both 10 seconds, end.
        #expect(await eventually { await harness.relay.isHoldingRefusal(ofEvent: event.id) })
        #expect(await eventually { harness.clock.pendingWaits.filter { $0 == .seconds(10) }.count == 2 })
        harness.clock.advance(by: .seconds(10))

        #expect(await publishing.value == .refused(refusal))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
    }

    @Test func aChallengeAfterTheRefusalStillLiftsItWithinTheTimeout() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()

        socket.deliver(.closed(subscriptionID: "all", reason: RelayReason("auth-required: log in")))
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "all", filters: [Filter()]))

        // The deadline passing later changes nothing: the socket was challenged.
        harness.clock.advance(by: .seconds(10))
        let event = try makeEvent()
        socket.deliver(.event(subscriptionID: "all", event))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(event, relay: relayURL))
    }

    @Test func onceTheCredentialTimeoutPassedALaterRefusalOnTheSocketIsFinalAtOnce() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let first = try await harness.relay.subscribe(to: [Filter()], id: "first")
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("auth-required: log in")
        socket.deliver(.closed(subscriptionID: "first", reason: refusal))
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))
        var firstUpdates = first.makeAsyncIterator()
        #expect(await firstUpdates.next() == .closed(refusal, relay: relayURL))

        // No new challenge came: the socket's credentials are settled, so no second wait starts.
        let second = try await harness.relay.subscribe(to: [Filter()], id: "second")
        _ = try await socket.nextClientMessage()
        socket.deliver(.closed(subscriptionID: "second", reason: refusal))
        var secondUpdates = second.makeAsyncIterator()
        #expect(await secondUpdates.next() == .closed(refusal, relay: relayURL))
        #expect(await secondUpdates.next() == nil)
    }

    @Test func aChallengeAfterTheCredentialTimeoutPassedIsStillAnswered() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()
        socket.deliver(.closed(subscriptionID: "all", reason: RelayReason("auth-required: log in")))
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(RelayReason("auth-required: log in"), relay: relayURL))

        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))
        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })
    }

    @Test func aChallengeWithNoVerdictEndsTheHeldRefusalOnceTheCredentialTimeoutPasses() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()
        socket.deliver(.challenge("challenge-1"))
        _ = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)

        // The relay never gives its verdict on the response.
        let refusal = RelayReason("auth-required: log in")
        socket.deliver(.closed(subscriptionID: "all", reason: refusal))
        #expect(await eventually { await harness.relay.isHoldingRefusal(of: "all") })
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(10))

        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
        #expect(await harness.relay.acceptedKeys.isEmpty)
        #expect(harness.relay.session.withState { $0.credentialPhase } == .settled(accepted: []))
    }

    @Test func aVerdictThatComesInTimeStopsTheCredentialTimeout() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()
        socket.deliver(.challenge("challenge-1"))
        let response = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        socket.acknowledge(response)
        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })

        // The timeout passing later takes back no accepted key.
        harness.clock.advance(by: .seconds(10))
        let event = try makeEvent()
        socket.deliver(.event(subscriptionID: "all", event))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(event, relay: relayURL))
        #expect(await harness.relay.acceptedKeys == [alice.publicKey])
    }

    @Test func aRefusalAfterOneKeyWasAcceptedIsFinalWhenTheOtherKeyIsRefused() async throws {
        let harness = RelayHarness(credentials: [alice, bob])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()
        socket.deliver(.challenge("challenge-1"))
        let logins = try await readChallengeResponses(on: socket, challenge: "challenge-1", keys: [alice, bob])
        let bobResponse = try #require(logins[bob.publicKey])
        socket.acknowledge(try #require(logins[alice.publicKey]))
        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })

        // Refused with alice's key accepted: only bob's could lift it, and the relay refuses that one.
        let refusal = RelayReason("auth-required: members only")
        socket.deliver(.closed(subscriptionID: "all", reason: refusal))
        #expect(await eventually { await harness.relay.isHoldingRefusal(of: "all") })
        socket.deliver(.eventResult(eventID: bobResponse.id, isAccepted: false, reason: RelayReason("blocked: no")))

        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
    }

    @Test func aChallengeAtConnectWithNoVerdictLetsTheSubscriptionsGoOutOnceTheCredentialTimeoutPasses() async throws {
        let sink = InMemoryLogSink()
        let harness = RelayHarness(
            credentials: [alice, bob],
            configuration: Relay.Configuration(
                connection: WebSocketConnection.Configuration(pingInterval: nil),
                challengeTimeout: .seconds(2)
            ),
            log: Log(category: "tests", sink: sink)
        )
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()
        let logins = try await readChallengeResponses(on: socket, challenge: "challenge-1", keys: [alice, bob])
        let bobResponse = try #require(logins[bob.publicKey])

        // The relay never gives its verdict on alice's key, and what else it sends meanwhile doesn't make the client
        // wait longer. Its verdict on bob's comes after the notice, so once it's logged, both are taken.
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(5))
        socket.deliver(.notice("still here"))
        socket.deliver(.eventResult(eventID: bobResponse.id, isAccepted: false, reason: RelayReason("blocked: no")))
        #expect(await sink.waitForEntry { $0.message.contains("refused a credential") } != nil)
        harness.clock.advance(by: .seconds(5))

        // The socket opens without either key, rather than failing the attempt.
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "all", filters: [Filter()]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(harness.relay.session.withState { $0.credentialPhase } == .settled(accepted: []))
        var notices = harness.relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "still here")
        withExtendedLifetime(subscription) {}
    }
}
