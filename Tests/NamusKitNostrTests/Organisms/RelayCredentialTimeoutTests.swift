import Foundation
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
        // The publish's timeout and the challenge's deadline, both 10 seconds.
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
        let aliceResponse = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        let bobResponse = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: bob)
        socket.acknowledge(aliceResponse)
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
        let harness = RelayHarness(
            credentials: [alice],
            configuration: Relay.Configuration(
                connection: WebSocketConnection.Configuration(pingInterval: nil),
                challengeTimeout: .seconds(2)
            )
        )
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()
        _ = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)

        // The relay never gives its verdict, and what else it sends meanwhile doesn't make the client wait longer.
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(10)) })
        harness.clock.advance(by: .seconds(5))
        socket.deliver(.notice("still here"))
        harness.clock.advance(by: .seconds(5))

        // The socket opens without the key, rather than failing the attempt.
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "all", filters: [Filter()]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(harness.relay.session.withState { $0.credentialPhase } == .settled(accepted: []))
        var notices = harness.relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "still here")
        withExtendedLifetime(subscription) {}
    }

    @Test func aRefusalReadWhileANewSocketIsSetUpGoesAgainOnceThatSocketAcceptsAKey() async throws {
        let network = ScriptedNetworkMonitor(path: NetworkPath(interface: .wifi))
        let harness = RelayHarness(
            credentials: [alice],
            configuration: Relay.Configuration(
                connection: WebSocketConnection.Configuration(pingInterval: nil),
                challengeTimeout: .seconds(5)
            ),
            networkMonitor: network
        )
        // The first socket's relay sends no challenge.
        await harness.relay.start()
        let first = try await harness.server.nextSocket()
        first.accept()
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(5)) })
        harness.clock.advance(by: .seconds(5))
        await harness.relay.waitUntil { $0 == .open }

        // The device moves to another network: a second socket is set up while the first carries the traffic.
        network.setPath(NetworkPath(interface: .cellular))
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(1)) })
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(5)) })

        // A subscription made meanwhile goes out on the first socket, whose relay refuses it for want of credentials.
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "late")
        #expect(try await first.nextClientMessage() == .request(subscriptionID: "late", filters: [Filter()]))
        let refusal = RelayReason("auth-required: log in")
        first.deliver(.closed(subscriptionID: "late", reason: refusal))
        #expect(await eventually { await harness.relay.isHoldingRefusal(of: "late") })

        // The second socket's relay challenges as it opens and accepts the key; then the traffic moves to it.
        second.deliver(.challenge("challenge-2"))
        second.acknowledge(try await readChallengeResponse(on: second, challenge: "challenge-2", key: alice))
        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(2)) })
        harness.clock.advance(by: .seconds(10))

        #expect(try await second.nextClientMessage() == .request(subscriptionID: "late", filters: [Filter()]))
        let event = try makeEvent()
        second.deliver(.event(subscriptionID: "late", event))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(event, relay: relayURL))
    }
}

extension Relay {
    /// Whether the subscription with `id` is holding a refusal for want of credentials.
    func isHoldingRefusal(of id: String) -> Bool {
        channels[id]?.heldRefusal != nil
    }
}
