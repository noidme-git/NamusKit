import Foundation
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct HeartbeatTests {
    /// A connection that pings every 10 seconds, and gives up on a socket after two pings in a row go unanswered.
    private static var pinging: WebSocketConnection.Configuration {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.pingInterval = .seconds(10)
        configuration.missedPingLimit = 2
        return configuration
    }

    /// Moves the clock by one interval, to the next ping, and waits until the socket has it.
    ///
    /// Every wait is set for a moment on the clock, so moving it by the interval reaches the next ping even when the
    /// heartbeat starts waiting a little after the move.
    private func nextPing(_ harness: Harness, on socket: ScriptedSocket) async {
        let pings = socket.pingCount
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(10))
        #expect(await eventually { socket.pingCount == pings + 1 })
    }

    /// Answers the ping waiting for its pong, and returns once the heartbeat has taken the pong: its wait for the pong
    /// is over, and it waits for the next ping. Until then, moving the clock could end the wait for the pong first,
    /// however soon the pong came, and count the answered ping as missed.
    private func answerPing(_ harness: Harness, on socket: ScriptedSocket) async {
        // The ping's deadline is the only wait, so the next one to start is the heartbeat's, after the pong.
        await harness.clock.waitForSleepers(count: 1)
        let sleeps = harness.clock.startedSleepCount
        socket.setAnswersPings(true)
        socket.setAnswersPings(false)
        #expect(await eventually { harness.clock.startedSleepCount > sleeps })
    }

    @Test func anOpenConnectionPingsEveryInterval() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        #expect(socket.pingCount == 0)

        await harness.clock.waitForSleepers(count: 1)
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
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(10))

        await harness.connection.waitUntil { $0.retryReason == .timedOut }
        #expect(first.isClosed)
        await harness.clock.waitForSleepers(count: 1)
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
        // The first ping is missed at 20 seconds, and the second goes at once; its pong comes before it's missed.
        await nextPing(harness, on: socket)
        await answerPing(harness, on: socket)

        await nextPing(harness, on: socket)
        // The third is missed at 40 seconds: one miss since an answer, under the limit of two.
        await nextPing(harness, on: socket)
        #expect(socket.pingCount == 4)
        #expect(harness.connection.state == .open)
        #expect(socket.isClosed == false)
    }

    @Test func aBusySocketIsNotTakenForADeadOne() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        socket.setAnswersPings(false)

        for number in 1...6 {
            await harness.clock.waitForSleepers(count: 1)
            harness.clock.advance(by: .seconds(5))
            socket.deliver(.text("\(number)"))
            #expect(await eventually { harness.connection.inbox.unreadCount == number })
        }
        #expect(socket.pingCount == 0)
        #expect(harness.connection.state == .open)
    }

    @Test func aSocketSendingALongMessageIsNotTakenForADeadOne() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        socket.setAnswersPings(false)
        socket.setHoldsSends(true)
        let sending = Task { try await harness.connection.send(.binary(Data(count: 1_000_000))) }
        _ = try await socket.nextHeldSend()

        // A write holds the pings off for 2 × 10 seconds; it finishes before then.
        for _ in 0..<2 {
            await harness.clock.waitForSleepers(count: 1)
            harness.clock.advance(by: .seconds(9))
        }
        socket.completeHeldSend()
        try await sending.value
        #expect(socket.pingCount == 0)
        #expect(harness.connection.state == .open)
    }

    @Test func aSocketFailingBetweenPingsIsDroppedAtOnce() async throws {
        let harness = Harness(configuration: Self.pinging)
        let socket = try await harness.open()
        await harness.clock.waitForSleepers(count: 1)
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
        await harness.clock.waitForSleepers(count: 1)
        await harness.connection.stop()

        #expect(await eventually { harness.clock.sleeperCount == 0 })
        harness.clock.advance(by: .seconds(60))
        #expect(socket.pingCount == 0)
    }
}
