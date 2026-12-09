import Foundation
import NamusKitAPI
import NamusKitCore
@testable import NamusKitRealtime
import Testing

/// Every operation in this kit that opens or closes a socket, changes state, makes a decision or fails writes to the
/// log it's given: at the level docs/KITS.md sets, under its part's category, and never with a URL, a header, a
/// network's identifier, a server's close reason or what a message says.
///
/// The tests drive the connection, its connector and its network monitor, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    /// Text the tests put in messages and close reasons. No entry may carry it.
    static let personalText = "alice 1234"

    // MARK: The connection

    @Test func aConnectionLogsItsLifeAndTheMessagesItCarries() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        try await harness.connection.send(.text(Self.personalText))
        socket.deliver(.binary(Data(Self.personalText.utf8)))
        await expectEventually(harness, .debug, "realtime", "Received a binary message")
        await harness.connection.stop()

        expectEntry(harness, .info, "realtime", "Starting")
        expectEntry(harness, .debug, "realtime", "Now connecting")
        expectEntry(harness, .debug, "realtime.opening", "The handshake finished; no authentication to run")
        expectEntry(harness, .info, "realtime", "Open, after 0 failed attempt(s) in a row")
        expectEntry(harness, .debug, "realtime", "Now open")
        expectEntry(harness, .debug, "realtime", "Queued a message: 1 waiting")
        expectEntry(harness, .debug, "realtime", "Wrote a message: 0 waiting")
        expectEntry(harness, .info, "realtime", "Stopping")
        expectEntry(harness, .debug, "realtime", "Now closed")
        expectNothingPersonal(harness)
    }

    @Test func aConnectionLogsFailedAttemptsAndRetries() async throws {
        let harness = Harness()
        await harness.connection.start()
        let refused = try await harness.server.nextSocket()
        await harness.fail(refused, with: .handshakeRejected(statusCode: 503, retryAfter: nil))
        harness.clock.advance(by: .seconds(1))
        let opened = try await harness.server.nextSocket()
        opened.accept()
        await harness.connection.waitUntil(.open)
        await harness.connection.start()
        await harness.fail(opened, with: .closedByServer(code: 4000, reason: Self.personalText))
        await harness.connection.start()

        expectEntry(harness, .debug, "realtime.opening", "The handshake failed: handshake rejected (status 503)")
        expectEntry(harness, .warning, "realtime", "Attempt failed, 1 in a row: handshake rejected (status 503)")
        expectEntry(harness, .debug, "realtime", "Retrying in 1.0 seconds")
        expectEntry(harness, .debug, "realtime", "Now waiting to retry")
        expectEntry(harness, .info, "realtime", "Open, after 1 failed attempt(s) in a row")
        expectEntry(
            harness,
            .warning,
            "realtime",
            "The socket failed, soon after opening: closed by server (code 4000)"
        )
        expectEntry(harness, .info, "realtime", "Trying again now, as asked")
        expectNothingPersonal(harness)
    }

    @Test func aConnectionLogsWhenItGivesUpAndWhatItFails() async throws {
        let gate = Gate()
        let harness = Harness(authenticator: ClosureAuthenticator { _ in
            await gate.wait()
            throw RealtimeError.authenticationRejected
        })
        await harness.connection.start()
        try await harness.server.nextSocket().accept()
        let sending = Task { try await harness.connection.send(.text(Self.personalText)) }
        await waitUntil { await harness.connection.waitingMessageCount == 1 }
        gate.open()
        await #expect(throws: RealtimeError.authenticationRejected) { try await sending.value }

        expectEntry(harness, .debug, "realtime.opening", "The handshake finished; authenticating")
        expectEntry(harness, .debug, "realtime.opening", "The authentication failed: authentication rejected")
        expectEntry(harness, .error, "realtime", "Closed after 1 failed attempt(s) in a row: authentication rejected")
        expectEntry(harness, .debug, "realtime", "Failed 1 waiting message(s): authentication rejected")
        expectNothingPersonal(harness)
    }

    @Test func anAuthenticationLogsWhatItForwards() async throws {
        let harness = Harness(authenticator: ClosureAuthenticator { socket in
            socket.forward(.text(Self.personalText))
        })
        await harness.connection.start()
        try await harness.server.nextSocket().accept()
        await harness.connection.waitUntil(.open)

        expectEntry(harness, .debug, "realtime.opening", "Authenticated")
        expectEntry(harness, .debug, "realtime", "The authentication forwarded 1 message(s)")
        expectNothingPersonal(harness)
    }

    // MARK: Sending

    @Test func aFullQueueAndCancelledMessagesAreLogged() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.sendQueueCapacity = 1
        configuration.overflowPolicy = .refuseNew
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        _ = try await harness.server.nextSocket()
        let waiting = Task { try await harness.connection.send(.text(Self.personalText)) }
        await waitUntil { await harness.connection.waitingMessageCount == 1 }
        await #expect(throws: RealtimeError.queueFull) {
            try await harness.connection.send(.text(Self.personalText))
        }
        waiting.cancel()
        await #expect(throws: RealtimeError.cancelled) { try await waiting.value }
        let cancelledFirst = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await harness.connection.send(.text(Self.personalText))
        }
        await #expect(throws: RealtimeError.cancelled) { try await cancelledFirst.value }

        expectEntry(harness, .warning, "realtime", "The send queue is full: 1 message(s) turned away")
        expectEntry(harness, .debug, "realtime", "A cancelled message left the queue")
        expectEntry(harness, .debug, "realtime", "Turned a message away: its task was cancelled")
        expectNothingPersonal(harness)
    }

    @Test func failedWritesAreLoggedByWhatComesOfThem() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.maximumWriteAttempts = 2
        let harness = Harness(configuration: configuration)
        let first = try await harness.open()
        first.setHoldsSends(true)
        let failing = Task { try await harness.connection.send(.text(Self.personalText)) }
        _ = try await first.nextHeldSend()
        first.failHeldSend(with: .connectionFailed(.networkConnectionLost))
        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.setHoldsSends(true)
        second.accept()
        _ = try await second.nextHeldSend()
        second.failHeldSend(with: .connectionFailed(.networkConnectionLost))
        await #expect(throws: RealtimeError.connectionFailed(.networkConnectionLost)) { try await failing.value }

        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(2))
        let third = try await harness.server.nextSocket()
        third.setHoldsSends(true)
        third.accept()
        let cancelled = Task { try await harness.connection.send(.text(Self.personalText)) }
        _ = try await third.nextHeldSend()
        cancelled.cancel()
        await waitUntil { await harness.connection.write?.failsWith == .cancelled }
        third.failHeldSend(with: .connectionFailed(.networkConnectionLost))
        await #expect(throws: RealtimeError.cancelled) { try await cancelled.value }

        let lost = "connection failed (URLError \(URLError.Code.networkConnectionLost.rawValue))"
        expectEntry(
            harness,
            .warning,
            "realtime",
            "A write failed (\(lost)): the message goes again on the next socket"
        )
        expectEntry(harness, .error, "realtime", "A message failed 2 write(s): \(lost)")
        expectEntry(harness, .debug, "realtime", "A message was cancelled while it was being written")
        expectEntry(harness, .debug, "realtime", "A write failed, and its message with it: cancelled")
        expectNothingPersonal(harness)
    }

    // MARK: Receiving

    @Test func aReaderThatFallsBehindHoldsTheReadsBack() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.receiveQueueCapacity = 1
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()
        socket.deliver(.text(Self.personalText))
        await expectEventually(harness, .notice, "realtime", "1 messages wait unread: holding the socket's reads back")
        expectEntry(harness, .debug, "realtime", "Received a text message")
        expectNothingPersonal(harness)
    }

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

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitRealtime")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.allCategories {
            #expect(category.wholeMatch(of: /realtime(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ category: String, _ message: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.category, entry.message)
        }

        var description: String {
            "\(level) \(category) \(message)"
        }
    }

    /// Moves the clock by one ping interval, and waits until the socket has the ping.
    func nextPing(_ harness: Harness, on socket: ScriptedSocket) async {
        let pings = socket.pingCount
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(10))
        await waitUntil { socket.pingCount == pings + 1 }
    }

    /// Whether the harness's log holds an entry at `level` under `category` whose message holds `fragment`.
    static func contains(_ harness: Harness, _ level: LogLevel, _ category: String, _ fragment: String) -> Bool {
        harness.logs.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ harness: Harness,
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(
            Self.contains(harness, level, category, fragment),
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Waits for an entry a task of the connection's own writes, such as its receive loop.
    func expectEventually(
        _ harness: Harness,
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        await waitUntil({ Self.contains(harness, level, category, fragment) }, sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show
    /// the URL, a message's text or a close reason.
    func expectNothingPersonal(_ harness: Harness, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(harness.logs.entries.isEmpty == false, sourceLocation: sourceLocation)
        Self.expectNothingPersonal(in: harness.logs.entries, sourceLocation: sourceLocation)
    }

    static func expectNothingPersonal(in entries: [LogEntry], sourceLocation: SourceLocation = #_sourceLocation) {
        let hidden = ["alice", "1234", "example.com", "home", "office"]
        for entry in entries {
            #expect(
                LogCoverage.allCategories.contains(entry.category),
                "\(entry.category)",
                sourceLocation: sourceLocation
            )
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// A route that can't carry anything yet, as a private route that's still starting.
struct UnreadyRoute: NetworkRoute {
    func session(for request: URLRequest) async throws(APIError) -> URLSession {
        throw .routeUnavailable
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "WebSocketConnection": "realtime",
        "URLSessionWebSocketConnector": "realtime.connector",
        "SystemNetworkMonitor": "realtime.network"
    ]

    /// Every category the kit writes under: the public types' own, and those of the parts a connection runs, each
    /// socket's opening and its pings.
    static let allCategories = Set(categories.values).union(["realtime.opening", "realtime.heartbeat"])

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "RealtimeError": "A value: the error this kit throws, which the connection logs by its description.",
        "SocketMessage": "A value: a message, whose content is never logged; the connection logs its kind.",
        "NetworkPath": "A value: the connection and the system monitor log its kind, never its identifier.",
        "NetworkMonitor": "A protocol: the system monitor logs what it sees.",
        "SocketAuthenticator": "A protocol: the connection logs each authentication's outcome.",
        "WebSocket": "A protocol: the connection logs what happens on each socket.",
        "WebSocketConnector": "A protocol: the connection logs each opening; the URLSession connector logs its own.",
        "PendingSocket": "Passes an authenticator's calls through to its socket; the connection logs the outcome.",
        "ScriptedNetworkMonitor": "A stand-in for tests and previews: fakes don't log.",
        "ScriptedServer": "A stand-in for tests and previews: fakes don't log.",
        "ScriptedSocket": "A stand-in for tests and previews: fakes don't log."
    ]

    /// Branches that log but that no test brings about: the connection turns a message away as closed only when it
    /// closes between `send(_:)` checking its state and queueing the message, which run in one turn of its actor; and
    /// the URLSession connector refuses a redirect only on a real server's handshake.
    static let undriven = [
        "realtime: Turned a message away: the connection is closed",
        "realtime.connector: Didn't follow a redirect on a socket's handshake"
    ]
}
