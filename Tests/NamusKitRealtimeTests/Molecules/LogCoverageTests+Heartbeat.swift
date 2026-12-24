import Foundation
import NamusKitCore
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

/// What the heartbeat logs when a pong is late on a busy socket and when a ping fails, driven on the heartbeat itself:
/// through a connection, a socket's failure reaches its receive loop too, which may end the heartbeat before its ping
/// fails.
extension LogCoverageTests {
    @Test func theHeartbeatLogsALatePongOnABusySocketAndAPingThatFails() async throws {
        let sink = InMemoryLogSink()
        let clock = ManualClock()
        let server = ScriptedServer()
        let connecting = Task { try await server.connect(socketRequest) }
        let socket = try await server.nextSocket()
        socket.accept()
        _ = try await connecting.value
        socket.setAnswersPings(false)
        let activity = SocketActivity(openedAt: .zero)
        let beating = Task {
            await Heartbeat.run(
                on: socket,
                activity: activity,
                every: .seconds(5),
                missedLimit: 1,
                stopwatch: Stopwatch(clock),
                log: Log(category: "app", sink: sink, minimumLevel: .debug)
            )
        }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { socket.pingCount == 1 })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3))
        activity.messageReceived(at: .seconds(8))
        clock.advance(by: .seconds(2))
        // The ping at 5 s timed out at 10 s, but a message came at 8 s: the next ping is due at 13 s.
        #expect(await eventually { clock.pendingWaits == [.seconds(3)] })
        clock.advance(by: .seconds(3))
        #expect(await eventually { socket.pingCount == 2 })
        socket.fail(with: .connectionFailed(.networkConnectionLost))
        #expect(await beating.value == .connectionFailed(.networkConnectionLost))

        let lost = "connection failed (URLError \(URLError.Code.networkConnectionLost.rawValue))"
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "realtime.heartbeat", "Pinging a quiet socket"),
            Written(.debug, "realtime.heartbeat", "The pong is late, but the socket carried traffic meanwhile"),
            Written(.debug, "realtime.heartbeat", "Pinging a quiet socket"),
            Written(.debug, "realtime.heartbeat", "A ping failed: \(lost)")
        ])
        Self.expectNothingPersonal(in: sink.entries)
    }
}
