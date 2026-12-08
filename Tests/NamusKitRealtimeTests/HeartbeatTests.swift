@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct HeartbeatTests {
    /// A connection that pings every 10 seconds, and gives up on a socket after two pings in a row go unanswered.
    private static var pinging: WebSocketConnection.Configuration {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.heartbeatInterval = .seconds(10)
        configuration.missedHeartbeatLimit = 2
        return configuration
    }

    /// Moves the clock to the next ping, and waits until the socket has it.
    private func nextPing(_ harness: Harness, on socket: ScriptedSocket) async {
        let pings = socket.pingCount
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: harness.clock.pendingWaits[0])
        await waitUntil { socket.pingCount == pings + 1 }
    }

    @Test func anOpenConnectionPingsEveryInterval() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        #expect(socket.pingCount == 0)

        await harness.clock.waitForSleepers(1)
        #expect(harness.clock.pendingWaits == [.seconds(10)])
        await nextPing(harness, on: socket)
        await nextPing(harness, on: socket)
        #expect(socket.pingCount == 2)
        #expect(harness.connection.state == .open)
    }

    @Test func aSocketThatStopsAnsweringIsReplaced() async throws {
        let harness = Harness(configuration: Self.pinging)
        let first = try await harness.open()
        first.setAnswersPings(false)

        await nextPing(harness, on: first)
        await nextPing(harness, on: first)
        #expect(harness.connection.state == .open)
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(10))

        await harness.connection.waitUntil { $0.retryReason == .timedOut }
        #expect(first.isClosed)
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        await harness.connection.waitUntil(.open)
    }

    @Test func anAnsweredPingStartsTheCountOfMissedOnesAgain() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        socket.setAnswersPings(false)
        await nextPing(harness, on: socket)

        socket.setAnswersPings(true)
        await nextPing(harness, on: socket)
        socket.setAnswersPings(false)
        await nextPing(harness, on: socket)
        await harness.clock.waitForSleepers(1)
        harness.clock.advance(by: .seconds(10))

        await waitUntil { socket.pingCount == 4 }
        #expect(harness.connection.state == .open)
        #expect(socket.isClosed == false)
    }

    @Test func aSocketFailingBetweenPingsIsDroppedAtOnce() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        await harness.clock.waitForSleepers(1)
        socket.fail(with: .connectionFailed(.networkConnectionLost))

        await harness.connection.waitUntil { $0.retryReason == .connectionFailed(.networkConnectionLost) }
        #expect(socket.isClosed)
    }

    @Test func withoutAnIntervalThereAreNoPings() async throws {
        let harness = Harness()
        let socket = try await harness.open()

        #expect(harness.clock.sleeperCount == 0)
        harness.clock.advance(by: .seconds(3600))
        #expect(socket.pingCount == 0)
    }

    @Test func aClosedSocketIsNoLongerPinged() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        await harness.clock.waitForSleepers(1)
        await harness.connection.stop()

        await waitUntil { harness.clock.sleeperCount == 0 }
        harness.clock.advance(by: .seconds(60))
        #expect(socket.pingCount == 0)
    }
}
