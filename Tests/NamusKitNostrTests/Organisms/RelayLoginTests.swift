import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// Logins through a signer (NIP-42): each is signed asynchronously, as by a signer that asks a person, carries the
/// proof tags its credential makes, and is bounded, with the relay's verdict, by the credential timeout.
@Suite(.timeLimit(.minutes(1)))
struct RelayLoginTests {
    // MARK: Signing

    @Test func aLoginGoesOnceItsSignerSignsAndWhatWaitedForItGoesAgainAfterTheVerdict() async throws {
        let harness = RelayHarness()
        let signer = FakeSigner(alice, delay: .seconds(3), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        let request = ClientMessage.request(subscriptionID: "inbox", filters: [Filter()])
        #expect(try await socket.nextClientMessage() == request)
        socket.deliver(.closed(subscriptionID: "inbox", reason: RelayReason("auth-required: log in")))
        socket.deliver(.challenge("challenge-1"))

        // The signer takes 3 seconds: nothing goes before it signs, then the login does.
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(3)) }
        #expect(try socket.sentClientMessages() == [request])
        harness.clock.advance(by: .seconds(3))
        let login = try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice)
        #expect(signer.requests == [.sign(login.unsignedEvent)])

        socket.acknowledge(login)
        #expect(try await socket.nextClientMessage() == request)
        #expect(await harness.relay.acceptedKeys == [alice.publicKey])
        withExtendedLifetime(subscription) {}
    }

    @Test func aLoginAtConnectWaitsForItsSignerBeforeTheSubscriptionsGoOut() async throws {
        let harness = RelayHarness(configuration: Self.challengedAtConnect)
        let signer = FakeSigner(alice, delay: .seconds(3), clock: harness.clock)
        await harness.relay.setCredentials([RelayCredential(signer: signer)])
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "inbox")
        await harness.relay.start()
        let socket = try await harness.server.nextSocket()
        socket.deliver(.challenge("challenge-1"))
        socket.accept()

        await waitUntil { harness.clock.pendingWaits.contains(.seconds(3)) }
        #expect(socket.sentMessages.isEmpty)
        harness.clock.advance(by: .seconds(3))
        socket.acknowledge(try await readChallengeResponse(on: socket, challenge: "challenge-1", key: alice))

        #expect(try await socket.nextClientMessage() == .request(subscriptionID: "inbox", filters: [Filter()]))
        await harness.relay.waitUntil { $0 == .open }
        #expect(await harness.relay.acceptedKeys == [alice.publicKey])
        withExtendedLifetime(subscription) {}
    }

    // MARK: Support

    /// A relay whose new sockets wait 2 seconds for a challenge, with no pings.
    static let challengedAtConnect = Relay.Configuration(
        connection: WebSocketConnection.Configuration(pingInterval: nil),
        challengeTimeout: .seconds(2)
    )
}
