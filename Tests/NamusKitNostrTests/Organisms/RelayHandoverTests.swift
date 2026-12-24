import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay sends while its connection hands over to a socket on a new network: the old socket carries the
/// traffic until the new one's setup ends, and the new one must then be told what was made meanwhile, once.
///
/// The tests play both sockets' servers. The new socket's setup waits for a challenge (NIP-42), which keeps the
/// handover open until the test ends it, with a challenge or without one.
@Suite(.timeLimit(.minutes(1)))
struct RelayHandoverTests {
    // MARK: Made while the new socket is set up

    @Test func aSubscriptionMadeWhileANewSocketIsSetUpGoesOutOnItOnceItsSetupEnds() async throws {
        let handover = HandoverHarness()
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()

        // The first socket still carries the traffic, so the subscription goes out there.
        let subscription = try await handover.relay.subscribe(to: [Filter()], id: "late")
        let request = ClientMessage.request(subscriptionID: "late", filters: [Filter()])
        #expect(try await first.nextClientMessage() == request)

        // No challenge comes on the second socket: its setup ends, and the traffic moves to it.
        handover.clock.advance(by: HandoverHarness.challengeWait)
        await handover.waitForTakeOver()
        #expect(try second.sentClientMessages() == [request])

        let event = try makeEvent()
        second.deliver(.event(subscriptionID: "late", event))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(event, relay: relayURL))
    }

    @Test func anEventPublishedWhileANewSocketIsSetUpGoesAgainOnItOnceItsSetupEnds() async throws {
        let handover = HandoverHarness()
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()

        // The event goes out on the first socket, whose relay doesn't answer before the traffic moves.
        let event = try makeEvent()
        let publishing = Task { await handover.relay.publish(event) }
        #expect(try await first.nextClientMessage() == .event(event))
        await waitUntil { handover.relay.isWaitingForAnAnswer(to: event) }

        handover.clock.advance(by: HandoverHarness.challengeWait)
        await handover.waitForTakeOver()
        #expect(try second.sentClientMessages() == [.event(event)])
        second.acknowledge(event)
        #expect(await publishing.value == .accepted(RelayReason("")))
    }

    // MARK: Refusals for want of credentials from the old socket

    @Test func aRefusalForWantOfCredentialsFromTheOldSocketGoesAgainOnTheNewSocketAfterItsLogin() async throws {
        let handover = HandoverHarness()
        let relay = handover.relay
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()
        let window = try await handover.refuseOnTheFirstSocket(first, reason: RelayReason("auth-required: log in"))

        // The second socket's relay challenges, and accepts the key: both go out on it after the login.
        second.deliver(.challenge("challenge-2"))
        second.acknowledge(try await readChallengeResponse(on: second, challenge: "challenge-2", key: alice))
        await handover.waitForTakeOver()
        #expect(try Array(second.sentClientMessages().dropFirst()) == [window.request, .event(window.event)])

        second.acknowledge(window.event)
        #expect(await window.publishing.value == .accepted(RelayReason("")))
        let delivered = try makeEvent("after the login")
        second.deliver(.event(subscriptionID: "late", delivered))
        var updates = window.subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(delivered, relay: relayURL))

        // Nothing is held for ever: once the wait for the first socket's credentials passes, its refusal is gone.
        handover.clock.advance(by: .seconds(10))
        await waitUntil { await relay.isHoldingRefusal(of: "late") == false }
    }

    @Test func aRefusalForWantOfCredentialsFromTheOldSocketEndsWithTheNewSocketsOwnOnceItRefusesTheKey() async throws {
        let handover = HandoverHarness()
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()
        let window = try await handover.refuseOnTheFirstSocket(first, reason: RelayReason("auth-required: log in"))

        // The second socket's relay refuses the key; both still go out on it, after its verdict.
        second.deliver(.challenge("challenge-2"))
        let login = try await readChallengeResponse(on: second, challenge: "challenge-2", key: alice)
        second.deliver(.eventResult(eventID: login.id, isAccepted: false, reason: RelayReason("blocked: no")))
        await handover.waitForTakeOver()
        #expect(try Array(second.sentClientMessages().dropFirst()) == [window.request, .event(window.event)])

        // Its relay refuses both for want of credentials too: with every verdict given, that refusal is final.
        let refusal = RelayReason("auth-required: members only")
        second.deliver(.closed(subscriptionID: "late", reason: refusal))
        second.deliver(.eventResult(eventID: window.event.id, isAccepted: false, reason: refusal))
        #expect(await window.publishing.value == .refused(refusal))
        var updates = window.subscription.makeAsyncIterator()
        #expect(await updates.next() == .closed(refusal, relay: relayURL))
        #expect(await updates.next() == nil)
    }

    // MARK: Each socket's own credentials

    @Test func aChallengeOnTheOldSocketLeavesTheNewSocketsLoginAlone() async throws {
        let handover = HandoverHarness()
        let relay = handover.relay
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()

        // The second socket's relay challenges; while its verdict is awaited, the first socket's relay challenges too.
        second.deliver(.challenge("challenge-2"))
        let login = try await readChallengeResponse(on: second, challenge: "challenge-2", key: alice)
        first.deliver(.challenge("challenge-1"))
        let oldLogin = try await readChallengeResponse(on: first, challenge: "challenge-1", key: alice)

        // The second socket's relay accepts the key, and the traffic moves there.
        second.acknowledge(login)
        await handover.waitForTakeOver()
        #expect(await relay.acceptedKeys == [alice.publicKey])

        // The first socket's verdict on its own challenge comes late, as it drains: it settles nothing on the second.
        first.deliver(.eventResult(eventID: oldLogin.id, isAccepted: false, reason: RelayReason("blocked: too late")))
        first.deliver(.notice("after the verdict"))
        var notices = relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "after the verdict")
        #expect(await relay.acceptedKeys == [alice.publicKey])
    }
}

// MARK: - The handover's script

/// A relay whose device moves to another network while it's open: the test accepts its first socket, whose relay sends
/// no challenge, then its second, whose setup waits for a challenge while the first carries the traffic.
struct HandoverHarness {
    /// How long each new socket's setup waits for a challenge.
    static let challengeWait = Duration.seconds(5)

    let harness: RelayHarness
    let network = ScriptedNetworkMonitor(path: NetworkPath(interface: .wifi))

    var relay: Relay { harness.relay }
    var clock: ManualClock { harness.clock }

    init(credentials: [PrivateKey] = [alice], log: Log = .disabled) {
        harness = RelayHarness(
            credentials: credentials,
            configuration: Relay.Configuration(
                connection: WebSocketConnection.Configuration(pingInterval: nil),
                challengeTimeout: Self.challengeWait
            ),
            networkMonitor: network,
            log: log
        )
    }

    /// Starts the relay, and returns its first socket once it's open, no challenge having come.
    func openFirstSocket() async throws -> ScriptedSocket {
        await relay.start()
        let first = try await harness.server.nextSocket()
        first.accept()
        await waitUntil { clock.pendingWaits.contains(Self.challengeWait) }
        clock.advance(by: Self.challengeWait)
        await relay.waitUntil { $0 == .open }
        return first
    }

    /// Moves the device to another network, and returns the socket the relay opens there while its setup waits for a
    /// challenge: the first socket still carries the traffic.
    func openSecondSocket() async throws -> ScriptedSocket {
        network.setPath(NetworkPath(interface: .cellular))
        await waitUntil { clock.pendingWaits.contains(.seconds(1)) }
        clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        await waitUntil { clock.pendingWaits.contains(Self.challengeWait) }
        return second
    }

    /// Returns once the traffic has moved to the second socket: the first then drains, for 2 seconds.
    func waitForTakeOver() async {
        await waitUntil { clock.pendingWaits.contains(.seconds(2)) }
    }

    /// What the first socket's relay refused for want of credentials while the second socket is set up.
    struct Refused {
        let subscription: Subscription
        let request: ClientMessage
        let event: Event
        let publishing: Task<PublishOutcome, Never>
    }

    /// Subscribes and publishes while the second socket is set up, and has the first socket's relay refuse both with
    /// `reason`; returns once the relay holds both refusals.
    func refuseOnTheFirstSocket(_ first: ScriptedSocket, reason: RelayReason) async throws -> Refused {
        let subscription = try await relay.subscribe(to: [Filter()], id: "late")
        let request = ClientMessage.request(subscriptionID: "late", filters: [Filter()])
        #expect(try await first.nextClientMessage() == request)
        let event = try makeEvent()
        let publishing = Task { [relay] in await relay.publish(event) }
        #expect(try await first.nextClientMessage() == .event(event))
        await waitUntil { relay.isWaitingForAnAnswer(to: event) }
        first.deliver(.closed(subscriptionID: "late", reason: reason))
        first.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: reason))
        await waitUntil { await relay.isHoldingRefusal(of: "late") }
        await waitUntil { await relay.isHoldingRefusal(ofEvent: event.id) }
        return Refused(subscription: subscription, request: request, event: event, publishing: publishing)
    }
}

extension ScriptedSocket {
    /// Every message the relay has sent on this socket, read as client messages, oldest first.
    func sentClientMessages() throws -> [ClientMessage] {
        try sentMessages.map { message in
            guard case .text(let text) = message else { throw UnexpectedMessage(message: message) }
            return try ClientMessage(parsing: text)
        }
    }
}

extension Relay {
    /// Whether the event with `id` is holding a refusal for want of credentials.
    func isHoldingRefusal(ofEvent id: Event.ID) -> Bool {
        publications[id]?.heldRefusal != nil
    }

    /// Whether `event` is written and waits for the relay's answer, so a new socket is sent it again.
    nonisolated func isWaitingForAnAnswer(to event: Event) -> Bool {
        session.withState { $0.unanswered[event.id] != nil }
    }
}
