import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitCoreTesting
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
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })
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
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })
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
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.setHoldsSends(true)
        second.accept()
        _ = try await second.nextHeldSend()
        second.failHeldSend(with: .connectionFailed(.networkConnectionLost))
        await #expect(throws: RealtimeError.connectionFailed(.networkConnectionLost)) { try await failing.value }

        await harness.connection.waitUntil { $0.isWaitingToRetry }
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(2))
        let third = try await harness.server.nextSocket()
        third.setHoldsSends(true)
        third.accept()
        let cancelled = Task { try await harness.connection.send(.text(Self.personalText)) }
        _ = try await third.nextHeldSend()
        cancelled.cancel()
        #expect(await eventually { await harness.connection.write?.failsWith == .cancelled })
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

    @Test func aReaderThatFallsBehindHoldsTheReadsBackAndIsLoggedOnceUntilItCatchesUp() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.receiveQueueCapacity = 1
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()
        var messages = harness.connection.messages().makeAsyncIterator()
        for _ in 0 ..< 3 {
            socket.deliver(.text(Self.personalText))
            #expect(await eventually { harness.connection.inbox.isHoldingBackReceives })
            #expect(await messages.next() == .text(Self.personalText))
        }
        // A reader already waiting takes the next message as it comes: the receive after it finds room at once.
        let reading = Task { [connection = harness.connection] in
            var next = connection.messages().makeAsyncIterator()
            return await next.next()
        }
        #expect(await eventually { harness.connection.inbox.waitingReaderCount == 1 })
        socket.deliver(.text(Self.personalText))
        #expect(await reading.value == .text(Self.personalText))
        await expectEventually(harness, .notice, "realtime", "The reader caught up, after 3 receive(s) waited for room")

        expectEntry(harness, .notice, "realtime", "1 messages wait unread: holding the socket's reads back")
        expectEntry(harness, .debug, "realtime", "Received a text message")
        let holding = harness.logs.entries.filter { $0.message.contains("holding the socket's reads back") }
        #expect(holding.count == 1)
        expectNothingPersonal(harness)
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
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(10))
        #expect(await eventually { socket.pingCount == pings + 1 })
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
        #expect(await eventually { Self.contains(harness, level, category, fragment) }, sourceLocation: sourceLocation)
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
