import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Synchronization
import Testing

extension LogCoverageTests {
    // MARK: Handing over to a new socket

    @Test func aHandoverLogsWhatTheNewSocketIsSentAndForgetsTheOldSocketsRefusalByCodeAndCount() async throws {
        let handover = HandoverHarness(log: log)
        let relay = handover.relay
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()
        let window = try await handover.refuseOnTheFirstSocket(first, reason: RelayReason("auth-required: alice"))

        // The second socket's relay accepts the key; it's sent both, and the first socket's refusals are forgotten.
        second.deliver(.challenge("alice-challenge"))
        second.acknowledge(try await readChallengeResponse(on: second, challenge: "alice-challenge", key: alice))
        await handover.waitForTakeOver()
        second.acknowledge(window.event)
        _ = await window.publishing.value
        handover.clock.advance(by: .seconds(10))
        #expect(await eventually { await relay.isHoldingRefusal(of: "late") == false })

        let relayToken = token(relayURL)
        expectEntry(.debug, "nostr.relay", "Holding the refusal of \(token("late")) until the credentials are settled")
        expectEntry(.info, "nostr.relay", "Presenting 1 credentials to \(relayToken) on a new socket")
        expectEntry(.info, "nostr.relay", "\(relayToken) accepted \(token(alice.publicKey.hexEncodedString()))")
        expectEntry(
            .debug,
            "nostr.relay",
            "Restored 1 subscription(s) and sent 1 unanswered event(s) again on a new socket"
        )
        expectEntry(.debug, "nostr.relay", "Forgot the refusal of \(token("late")) from an earlier socket")
        expectNothingPersonal(revealing: [window.event])
        withExtendedLifetime(window.subscription) {}
    }

    @Test func aSetupGivenUpOnWhileItWaitsForAChallengeLogsNoMissingChallenge() async throws {
        let failedReceives = FailedReceiveHold()
        let handover = HandoverHarness(log: log) { failedReceives.connector(over: $0) }
        _ = try await handover.openFirstSocket()
        _ = try await handover.openSecondSocket()

        // A second later, while the second socket's setup waits for a challenge, the device moves again, so the
        // connection gives that setup up for a third socket's. The setup's receive, given up on with it, ends only once
        // the third socket's setup waits: its timer, given up on too, has ended first.
        handover.clock.advance(by: .seconds(1))
        failedReceives.hold()
        handover.network.setPath(NetworkPath(interface: .wifi))
        #expect(await eventually { handover.clock.pendingWaits.contains(.seconds(1)) })
        handover.clock.advance(by: .seconds(1))
        try await handover.harness.server.nextSocket().accept()
        #expect(await eventually { handover.clock.pendingWaits.contains(HandoverHarness.challengeWait) })
        failedReceives.release()

        // Then the relay stops, which gives the third socket's setup up too.
        await handover.relay.stop()
        await settle()

        // Only the first socket's setup waited its whole time.
        expectEntry(.debug, "nostr.relay", "No challenge came on a new socket within 5.0 seconds")
        #expect(entries(saying: "No challenge came").count == 1)
        expectNothingPersonal()
    }
}

/// Holds, while a test asks it to, the end of every receive that fails on the sockets it opens: so a new socket's
/// setup, given up on, sees its timer end before its receive does, one of the orders the system may choose.
private final class FailedReceiveHold: Sendable {
    private struct State {
        var isHolding = false
        var held: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// Holds every receive that fails from now on, until ``release()``.
    func hold() {
        state.withLock { $0.isHolding = true }
    }

    /// Ends the receives held, and holds none from now on.
    func release() {
        let held = state.withLock { state in
            state.isHolding = false
            defer { state.held = [] }
            return state.held
        }
        held.forEach { $0.resume() }
    }

    /// A connector that opens `server`'s sockets with their failed receives under this hold.
    func connector(over server: ScriptedServer) -> any WebSocketConnector {
        Connector(server: server, hold: self)
    }

    /// Returns once the hold is released, cancelled or not; at once when it isn't holding.
    private func waitForRelease() async {
        await withCheckedContinuation { continuation in
            let isHolding = state.withLock { state in
                if state.isHolding {
                    state.held.append(continuation)
                }
                return state.isHolding
            }
            if !isHolding {
                continuation.resume()
            }
        }
    }

    private struct Connector: WebSocketConnector {
        let server: ScriptedServer
        let hold: FailedReceiveHold

        func connect(_ request: URLRequest) async throws(RealtimeError) -> any WebSocket {
            Socket(socket: try await server.connect(request), hold: hold)
        }

        func networkRouteChanges() -> AsyncStream<Void> {
            server.networkRouteChanges()
        }
    }

    private struct Socket: WebSocket {
        let socket: any WebSocket
        let hold: FailedReceiveHold

        func send(_ message: SocketMessage) async throws(RealtimeError) {
            try await socket.send(message)
        }

        func receive() async throws(RealtimeError) -> SocketMessage {
            do throws(RealtimeError) {
                return try await socket.receive()
            } catch {
                await hold.waitForRelease()
                throw error
            }
        }

        func ping() async throws(RealtimeError) {
            try await socket.ping()
        }

        func close() {
            socket.close()
        }
    }
}
