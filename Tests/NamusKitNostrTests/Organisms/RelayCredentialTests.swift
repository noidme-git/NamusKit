import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// NIP-42: the relay challenges the client for credentials; the client answers with a kind 22242 response per key.
///
/// The keys are given as `PrivateKey`s, through the relay's deprecated forms, which present each through a
/// ``LocalSigner``: so these tests prove the forwarders still do what those forms did.
@Suite(.timeLimit(.minutes(1)))
struct RelayCredentialTests {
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
        #expect(await eventually { harness.relay.session.withState { $0.credentialPhase == .settled(accepted: []) } })

        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "late")
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("auth-required: members only")
        socket.deliver(.closed(subscriptionID: "late", reason: refusal))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
    }

    @Test func everyKeyIsPresented() async throws {
        let harness = RelayHarness(credentials: [alice, bob])
        let socket = try await harness.open()

        socket.deliver(.challenge("challenge-1"))
        let logins = try await readChallengeResponses(on: socket, challenge: "challenge-1", keys: [alice, bob])
        socket.acknowledge(try #require(logins[alice.publicKey]))
        let refused = try #require(logins[bob.publicKey])
        socket.deliver(.eventResult(eventID: refused.id, isAccepted: false, reason: RelayReason("blocked: no")))

        #expect(await eventually { await harness.relay.acceptedKeys == [alice.publicKey] })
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

        #expect(await eventually { harness.clock.pendingWaits.contains(.seconds(2)) })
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
        await harness.relay.setCredentials([RelayCredential(signer: LocalSigner(bob))])

        socket.deliver(.challenge("challenge-2"))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-2", key: bob))
        #expect(await eventually { await harness.relay.acceptedKeys == [bob.publicKey] })
    }

    @Test func aLoginNoLongerWantedAsItStartsMakesNoTagsAndAsksNoSigner() async throws {
        let (tagRequests, tagsAsked) = AsyncStream.makeStream(of: LoginContext.self)
        let (logins, answered) = AsyncStream.makeStream(of: RelayCredential.Login.self)
        let signer = FakeSigner(alice)
        let credential = RelayCredential(signer: signer) { context in
            tagsAsked.yield(context)
            return []
        }

        // The relay gives the login up as it starts, as when a second challenge comes at once.
        await withDiscardingTaskGroup { group in
            group.addTask {
                withUnsafeCurrentTask { $0?.cancel() }
                await RelayCredential.logIn(
                    [credential], to: relayURL, challenge: "challenge-1", at: fixedNow, on: Stopwatch(ManualClock())
                ) { answered.yield($0) }
            }
        }
        // Work started for the login would run on a task of its own: the settle window gives it time to show.
        await settle()
        tagsAsked.finish()
        answered.finish()

        #expect(await tagRequests.reduce(into: []) { $0.append($1) }.isEmpty)
        #expect(signer.requests.isEmpty)
        let ended = await logins.reduce(into: []) { $0.append($1) }
        #expect(ended.map(\.publicKey) == [alice.publicKey])
        #expect(try #require(ended.first).response == .failure(.cancelled))
    }
}

/// Reads the client's challenge response, and checks it answers `challenge` for `key` on the test relay.
func readChallengeResponse(
    on socket: ScriptedSocket,
    challenge: String,
    key: PrivateKey,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws -> Event {
    let event = try await readLogin(on: socket, challenge: challenge, sourceLocation: sourceLocation)
    #expect(event.author == key.publicKey, sourceLocation: sourceLocation)
    return event
}

/// Reads the client's challenge responses for `keys`, in the order their signers finished, which may be any, checks
/// each answers `challenge` on the test relay, and returns them by key.
func readChallengeResponses(
    on socket: ScriptedSocket,
    challenge: String,
    keys: [PrivateKey],
    sourceLocation: SourceLocation = #_sourceLocation
) async throws -> [PublicKey: Event] {
    var responses: [PublicKey: Event] = [:]
    for _ in keys {
        let event = try await readLogin(on: socket, challenge: challenge, sourceLocation: sourceLocation)
        responses[event.author] = event
    }
    #expect(Set(responses.keys) == Set(keys.map(\.publicKey)), sourceLocation: sourceLocation)
    return responses
}

/// Reads the client's next message, and checks it's a login that answers `challenge` on the test relay, with
/// NIP-42's tags alone.
private func readLogin(
    on socket: ScriptedSocket,
    challenge: String,
    sourceLocation: SourceLocation
) async throws -> Event {
    guard case .challengeResponse(let event) = try await socket.nextClientMessage() else {
        Issue.record("Expected a challenge response", sourceLocation: sourceLocation)
        throw CancellationError()
    }
    #expect(event.kind == .challengeResponse, sourceLocation: sourceLocation)
    #expect(event.tags == [Event.Tag("relay", [relayURL.absoluteString]), Event.Tag("challenge", [challenge])],
            sourceLocation: sourceLocation)
    #expect(event.createdAt == fixedNow, sourceLocation: sourceLocation)
    #expect(event.content.isEmpty, sourceLocation: sourceLocation)
    return event
}
