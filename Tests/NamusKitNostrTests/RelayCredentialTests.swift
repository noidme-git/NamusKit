import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import Testing

/// NIP-42: the relay challenges the client for credentials; the client answers with a kind 22242 response per key.
@Suite(.timeLimit(.minutes(1)))
struct RelayCredentialTests {
    /// Reads the client's challenge response, and checks it answers `challenge` for `key` on the test relay.
    private func readChallengeResponse(
        on socket: ScriptedSocket,
        challenge: String,
        key: PrivateKey,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> Event {
        guard case .challengeResponse(let event) = try await socket.nextClientMessage() else {
            Issue.record("Expected a challenge response", sourceLocation: sourceLocation)
            throw CancellationError()
        }
        #expect(event.kind == .challengeResponse, sourceLocation: sourceLocation)
        #expect(event.author == key.publicKey, sourceLocation: sourceLocation)
        #expect(event.tags == [Event.Tag("relay", [relayURL.absoluteString]), Event.Tag("challenge", [challenge])],
                sourceLocation: sourceLocation)
        #expect(event.createdAt == fixedNow, sourceLocation: sourceLocation)
        #expect(event.content.isEmpty, sourceLocation: sourceLocation)
        return event
    }

    @Test func aSubscriptionRefusedForWantOfCredentialsGoesAgainOnceAKeyIsAccepted() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let filter = Filter(kinds: [.giftWrap], tags: ["p": [alice.publicKey.hexEncodedString()]])
        let subscription = try await harness.relay.subscribe(to: [filter], id: "inbox")
        _ = try await socket.nextClientMessage()

        let refusal = RelayReason("auth-required: we only serve the addressee")
        socket.deliver(.closed(subscriptionID: "inbox", reason: refusal))
        socket.deliver(.challenge("challenge-1"))
        let login = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        socket.acknowledge(login)

        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: [filter]))
        #expect(await harness.relay.acceptedKeys == [alice.publicKey])

        let wrap = try makeEvent(kind: .giftWrap, tags: [.publicKey(alice.publicKey)])
        socket.deliver(.event(subscriptionID: "inbox", wrap))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(wrap, relay: relayURL))
    }

    @Test func anEventRefusedForWantOfCredentialsGoesAgainOnceAKeyIsAccepted() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        let event = try makeEvent()

        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        socket.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("auth-required: log in")))
        socket.deliver(.challenge("challenge-1"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))

        #expect(try await socket.nextClientMessage() == .event(event))
        socket.acknowledge(event)
        #expect(await publishing.value == .accepted(RelayReason("")))
    }

    @Test func whenTheRelayRefusesTheCredentialsWhatWaitedForThemIsRefused() async throws {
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
        socket.deliver(.challenge("challenge-1"))
        let login = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        let loginRefusal = RelayReason("restricted: not a member")
        socket.deliver(.eventResult(eventID: login.id, isAccepted: false, reason: loginRefusal))

        #expect(await publishing.value == .refused(refusal))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
        #expect(await harness.relay.acceptedKeys.isEmpty)
    }

    @Test func withoutCredentialsARefusalForWantOfThemIsFinal() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "all")
        _ = try await socket.nextClientMessage()

        socket.deliver(.challenge("challenge-1"))
        socket.deliver(.closed(subscriptionID: "all", reason: RelayReason("auth-required: log in")))

        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(RelayReason("auth-required: log in"), relay: relayURL))
    }

    @Test func afterTheRelayRefusesTheCredentialsAtConnectARefusalIsFinal() async throws {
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
        let response = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        socket.deliver(.eventResult(eventID: response.id, isAccepted: false, reason: RelayReason("restricted: no")))
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "all", filters: [Filter()]))

        // No second challenge comes: the refusal is the relay's last word, delivered at once.
        let refusal = RelayReason("auth-required: members only")
        socket.deliver(.closed(subscriptionID: "all", reason: refusal))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
    }

    @Test func aRefusalAfterTheRelayRefusedEveryKeyIsFinal() async throws {
        let harness = RelayHarness(credentials: [alice])
        let socket = try await harness.open()
        socket.deliver(.challenge("challenge-1"))
        let response = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        socket.deliver(.eventResult(eventID: response.id, isAccepted: false, reason: RelayReason("restricted: no")))
        await waitUntil { harness.relay.session.withState { $0.credentialPhase == .settled(accepted: []) } }

        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "late")
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("auth-required: members only")
        socket.deliver(.closed(subscriptionID: "late", reason: refusal))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
    }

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
        await waitUntil { harness.clock.pendingWaits.filter { $0 == .seconds(10) }.count == 2 }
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
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(10)) }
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

    @Test func everyKeyIsPresented() async throws {
        let harness = RelayHarness(credentials: [alice, bob])
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        let first = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        let second = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: bob)
        socket.acknowledge(first)
        socket.deliver(.eventResult(eventID: second.id, isAccepted: false, reason: RelayReason("blocked: no")))

        await waitUntil { await harness.relay.acceptedKeys == [alice.publicKey] }
    }

    @Test func aChallengeAtConnectIsAnsweredBeforeTheSubscriptionsGoOut() async throws {
        let harness = RelayHarness(
            credentials: [alice],
            configuration: Relay.Configuration(
                connection: WebSocketConnection.Configuration(pingInterval: nil),
                challengeTimeout: .seconds(2)
            )
        )
        let filter = Filter(kinds: [.giftWrap])
        let subscription = try await harness.relay.subscribe(to: [filter], id: "inbox")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()

        let login = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        socket.deliver(.notice("welcome"))
        socket.acknowledge(login)

        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: [filter]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(await harness.relay.acceptedKeys == [alice.publicKey])
        var notices = harness.relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "welcome")
        withExtendedLifetime(subscription) {}
    }

    @Test func aRelayThatSendsNoChallengeCostsOnlyTheWait() async throws {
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
        socket.accept()

        await waitUntil { harness.clock.pendingWaits.contains(.seconds(2)) }
        harness.clock.advance(by: .seconds(2))
        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "all", filters: [Filter()]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(await harness.relay.acceptedKeys.isEmpty)
        withExtendedLifetime(subscription) {}
    }

    @Test func aFirstMessageThatIsntAChallengeIsPassedOn() async throws {
        let harness = RelayHarness(
            credentials: [alice],
            configuration: Relay.Configuration(
                connection: WebSocketConnection.Configuration(pingInterval: nil),
                challengeTimeout: .seconds(2)
            )
        )
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.notice("hello"))
        socket.accept()

        await harness.relay.waitUntil { $0 == .open }
        var notices = harness.relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "hello")
    }

    @Test func newCredentialsAnswerTheNextChallenge() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        await harness.relay.setCredentials([bob])

        socket.deliver(.challenge("challenge-2"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-2", key: bob))
        await waitUntil { await harness.relay.acceptedKeys == [bob.publicKey] }
    }
}
