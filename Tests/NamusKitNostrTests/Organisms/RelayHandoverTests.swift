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
    /// Whether `event` is written and waits for the relay's answer, so a new socket is sent it again.
    nonisolated func isWaitingForAnAnswer(to event: Event) -> Bool {
        session.withState { $0.unanswered[event.id] != nil }
    }
}
