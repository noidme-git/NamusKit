import Foundation
import NamusKitCore
@testable import NamusKitRealtime
import Testing

/// What a connection logs as networks come, go and change, what its pings log, and what the URLSession connector and
/// the system network monitor log.
extension LogCoverageTests {
    // MARK: Networks

    @Test func aConnectionLogsWaitingForANetworkAndItsComingBack() async throws {
        let network = ScriptedNetworkMonitor(path: .homeWiFi)
        let harness = Harness(network: network)
        await harness.connection.start()
        let first = try await harness.server.nextSocket()
        await waitUntil { network.watcherCount == 1 }
        await harness.fail(first, with: .handshakeRejected(statusCode: 429, retryAfter: .seconds(30)))
        network.setPath(.unavailable)
        await harness.connection.waitUntil(.waitingForNetwork)
        network.setPath(.homeWiFi)
        await waitUntil { harness.clock.pendingWaits.contains(.seconds(30)) }

        expectEntry(harness, .debug, "realtime", "The network path is now wifi")
        expectEntry(harness, .debug, "realtime", "The network path is now unavailable")
        expectEntry(harness, .notice, "realtime", "No network: waiting for one")
        expectEntry(harness, .info, "realtime", "A network came: trying again")
        expectEntry(harness, .notice, "realtime", "Waiting out the server's Retry-After")
        expectNothingPersonal(harness)
    }

    @Test func aHandoverLogsEachStepAndARetryAfterItFails() async throws {
        let harness = Harness(network: ScriptedNetworkMonitor(path: .homeWiFi))
        let old = try await harness.openOnNetwork()
        harness.network?.setPath(.cellular)
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(1))
        let new = try await harness.server.nextSocket()
        new.fail(with: .connectionFailed(.cannotConnectToHost))
        await waitUntil { old.pingCount == 1 }
        await expectEventually(harness, .debug, "realtime", "The old socket answered: it carries on")
        await waitUntil { harness.clock.pendingWaits == [.seconds(1)] }
        harness.clock.advance(by: .seconds(1))
        let again = try await harness.server.nextSocket()
        again.accept()
        await waitUntil { await harness.connection.drainingSocketCount == 1 }
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(2))
        await waitUntil { old.isClosed }

        let cannotConnect = "connection failed (URLError \(URLError.Code.cannotConnectToHost.rawValue))"
        expectEntry(harness, .debug, "realtime", "The network path is now cellular")
        expectEntry(harness, .debug, "realtime", "A new network: waiting until it holds for 1.0 seconds")
        expectEntry(harness, .debug, "realtime", "The new network held")
        expectEntry(
            harness,
            .info,
            "realtime",
            "The network changed: opening a socket on the new one before closing the old one"
        )
        expectEntry(
            harness,
            .warning,
            "realtime",
            "The socket on the new network failed, 1 in a row: \(cannotConnect)"
        )
        expectEntry(harness, .debug, "realtime", "Pinging the old socket, in case its network is gone")
        expectEntry(harness, .debug, "realtime", "Trying the new network again in 1.0 seconds")
        expectEntry(harness, .info, "realtime", "Trying the new network again")
        expectEntry(harness, .info, "realtime", "Moved to the socket on the new network")
        expectEntry(harness, .debug, "realtime", "Letting the old socket drain for 2.0 seconds")
        expectEntry(harness, .debug, "realtime", "Closed the drained socket")
        expectNothingPersonal(harness)
    }

    // MARK: Pings

    @Test func theHeartbeatLogsItsPingsAndASocketItGivesUpOn() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.pingInterval = .seconds(10)
        configuration.missedPingLimit = 2
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()
        await nextPing(harness, on: socket)
        socket.setAnswersPings(false)
        await nextPing(harness, on: socket)
        await nextPing(harness, on: socket)
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(10))
        await harness.connection.waitUntil { $0.retryReason == .timedOut }

        let category = "realtime.heartbeat"
        expectEntry(harness, .debug, category, "Pinging a quiet socket")
        expectEntry(harness, .debug, category, "The pong came")
        expectEntry(harness, .warning, category, "Missed 1 ping(s) in a row, of 2 allowed")
        expectEntry(harness, .debug, category, "Missed 2 ping(s) in a row: the socket counts as dead")
        expectEntry(harness, .warning, "realtime", "The socket failed, after holding: timed out")
        expectNothingPersonal(harness)
    }

    // MARK: The connector and the network monitor

    @Test func theConnectorLogsWhatItRefuses() async throws {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let refusing = URLSessionWebSocketConnector(log: log)
        let notASocket = URLRequest(url: try #require(URL(string: "https://example.com/alice")))
        await #expect(throws: RealtimeError.invalidURL) { _ = try await refusing.connect(notASocket) }
        let unready = URLSessionWebSocketConnector(route: UnreadyRoute(), log: log)
        await #expect(throws: RealtimeError.routeUnavailable) { _ = try await unready.connect(socketRequest) }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let socket = URLSessionWebSocket(
            task: session.webSocketTask(with: socketRequest),
            maximumMessageSize: 1,
            log: log
        )
        socket.close()
        socket.close()

        let category = "realtime.connector"
        #expect(sink.entries.map(Written.init) == [
            Written(.error, category, "Refused to open a socket for a URL that isn't an absolute ws or wss URL"),
            Written(.debug, category, "The route can't carry a socket now: APIError.routeUnavailable"),
            Written(.debug, category, "Closing the socket")
        ])
        Self.expectNothingPersonal(in: sink.entries)
    }

    @Test func theSystemMonitorLogsWhenItWatchesAndWhatItSees() async throws {
        let sink = InMemoryLogSink()
        let monitor = SystemNetworkMonitor(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        for await _ in monitor.pathUpdates() {
            break
        }
        await waitUntil { sink.entries.contains { $0.message == "Stopped watching the network path" } }

        let messages = sink.entries.map(\.message)
        #expect(messages.first == "Watching the network path")
        #expect(messages.contains { $0.hasPrefix("The system reports a ") && $0.hasSuffix(" path") })
        #expect(sink.entries.allSatisfy { $0.category == "realtime.network" && $0.level == .debug })
        Self.expectNothingPersonal(in: sink.entries)
    }
}
