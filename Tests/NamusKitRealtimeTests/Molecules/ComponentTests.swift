import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

struct OutboxTests {
    private struct Item: Identifiable, Equatable {
        let id: UInt64
    }

    private func items(_ ids: UInt64...) -> [Item] {
        ids.map(Item.init)
    }

    @Test func messagesComeOutOldestFirst() {
        var outbox = Outbox<Item>(capacity: 10, overflowPolicy: .refuseNew)
        for item in items(1, 2, 3) {
            #expect(outbox.add(item).isEmpty)
        }
        #expect(outbox.takeFirst() == Item(id: 1))
        #expect(outbox.takeFirst() == Item(id: 2))
        #expect(outbox.count == 1)
    }

    @Test func whenFullAndRefusingTheNewMessageIsTurnedAway() {
        var outbox = Outbox<Item>(capacity: 2, overflowPolicy: .refuseNew)
        _ = outbox.add(Item(id: 1))
        _ = outbox.add(Item(id: 2))
        #expect(outbox.add(Item(id: 3)) == items(3))
        #expect(outbox.removeAll() == items(1, 2))
    }

    @Test func whenFullAndDroppingTheOldestMakesRoom() {
        var outbox = Outbox<Item>(capacity: 2, overflowPolicy: .dropOldest)
        _ = outbox.add(Item(id: 1))
        _ = outbox.add(Item(id: 2))
        #expect(outbox.add(Item(id: 3)) == items(1))
        #expect(outbox.removeAll() == items(2, 3))
    }

    @Test func aMessagePutBackGoesFirst() {
        var outbox = Outbox<Item>(capacity: 10, overflowPolicy: .refuseNew)
        _ = outbox.add(Item(id: 2))
        outbox.putBack(Item(id: 1))
        #expect(outbox.removeAll() == items(1, 2))
    }

    @Test func aMessagePutBackGoesFirstEvenWhenTheOutboxIsFull() {
        var outbox = Outbox<Item>(capacity: 1, overflowPolicy: .refuseNew)
        _ = outbox.add(Item(id: 2))
        outbox.putBack(Item(id: 1))
        #expect(outbox.add(Item(id: 3)) == items(3))
        #expect(outbox.removeAll() == items(1, 2))
    }

    @Test func aMessageCanBeTakenOutByItsID() {
        var outbox = Outbox<Item>(capacity: 10, overflowPolicy: .refuseNew)
        for item in items(1, 2, 3) {
            _ = outbox.add(item)
        }
        #expect(outbox.remove(id: 2) == Item(id: 2))
        #expect(outbox.remove(id: 2) == nil)
        #expect(outbox.removeAll() == items(1, 3))
    }

    @Test func theCapacityIsAtLeastOne() {
        var outbox = Outbox<Item>(capacity: 0, overflowPolicy: .refuseNew)
        #expect(outbox.add(Item(id: 1)).isEmpty)
        #expect(outbox.add(Item(id: 2)) == items(2))
    }
}

struct RetryRulesTests {
    private var configuration = WebSocketConnection.Configuration.testing

    @Test func theLastAttemptTheMaximumAllowsClosesTheConnection() {
        var configuration = configuration
        configuration.retryPolicy.maximumAttempts = 3
        let failure = RealtimeError.timedOut
        #expect(configuration.retryDelay(after: failure, failures: 2, randomUnit: 0) == .seconds(2))
        #expect(configuration.retryDelay(after: failure, failures: 3, randomUnit: 0) == nil)
    }

    @Test func oneAttemptMeansNeverRetrying() {
        var configuration = configuration
        configuration.retryPolicy.maximumAttempts = 1
        #expect(configuration.retryDelay(after: .timedOut, failures: 1, randomUnit: 0) == nil)
    }

    @Test func aRetryAfterRaisesTheWaitButNeverLowersIt() {
        let rejected = { (seconds: Int64) in
            RealtimeError.handshakeRejected(statusCode: 503, retryAfter: .seconds(seconds))
        }
        #expect(configuration.retryDelay(after: rejected(30), failures: 1, randomUnit: 0) == .seconds(30))
        #expect(configuration.retryDelay(after: rejected(0), failures: 3, randomUnit: 0) == .seconds(4))
        #expect(configuration.retryDelay(after: rejected(300), failures: 1, randomUnit: 0) == .seconds(300))
        #expect(configuration.retryDelay(after: rejected(301), failures: 1, randomUnit: 0) == .seconds(300))
    }

    @Test func aRetryAfterLongerThanTheMaximumWaitsTheMaximum() {
        let maintenance = RealtimeError.handshakeRejected(statusCode: 503, retryAfter: .seconds(600))
        #expect(configuration.serverRequestedWait(after: maintenance) == .seconds(300))
        #expect(configuration.retryDelay(after: maintenance, failures: 1, randomUnit: 0) == .seconds(300))
    }

    @Test(arguments: [408, 429, 500, 502, 503, 504, 507, 511, 520, 521, 522, 523, 524, 530, 599])
    func theDefaultsRetryAHandshakeRefusedWithAStatusThatMayPass(statusCode: Int) {
        let defaults = WebSocketConnection.Configuration()
        #expect(defaults.isWorthRetrying(.handshakeRejected(statusCode: statusCode, retryAfter: nil)))
    }

    @Test(arguments: [400, 401, 403, 404, 410, 426, 501, 505])
    func theDefaultsCloseOnAHandshakeRefusedWithAStatusThatWouldComeAgain(statusCode: Int) {
        let defaults = WebSocketConnection.Configuration()
        #expect(defaults.isWorthRetrying(.handshakeRejected(statusCode: statusCode, retryAfter: nil)) == false)
    }

    @Test(arguments: [1012, 1013])
    func aServerAskingToComeBackLaterGetsAFullyRandomWait(code: Int) {
        let closed = RealtimeError.closedByServer(code: code, reason: nil)
        #expect(configuration.retryDelay(after: closed, failures: 1, randomUnit: 1) == .zero)
        #expect(configuration.retryDelay(after: closed, failures: 2, randomUnit: 0.25) == .milliseconds(1_500))
        #expect(configuration.retryDelay(after: .closedByServer(code: 1011, reason: nil), failures: 1, randomUnit: 1)
            == .seconds(1))
    }

    @Test func aSocketCheckWaitsAPingIntervalOrTheHandshakeTimeout() {
        var configuration = configuration
        #expect(configuration.socketCheckTimeout == .seconds(15))
        configuration.pingInterval = .seconds(10)
        #expect(configuration.socketCheckTimeout == .seconds(10))
    }

    @Test func aRetryAfterOnAStatusNotWorthRetryingStillCloses() {
        let refusal = RealtimeError.handshakeRejected(statusCode: 403, retryAfter: .seconds(5))
        #expect(configuration.retryDelay(after: refusal, failures: 1, randomUnit: 0) == nil)
    }

    @Test func theRetryableStatusesComeFromThePolicy() {
        var configuration = configuration
        configuration.retryPolicy.retryableStatusCodes = [401]
        #expect(configuration.isWorthRetrying(.handshakeRejected(statusCode: 401, retryAfter: nil)))
        #expect(configuration.isWorthRetrying(.handshakeRejected(statusCode: 503, retryAfter: nil)) == false)
    }

    @Test(arguments: zip(0...4, [15, 30, 60, 60, 60]))
    func theHandshakeTimeoutDoublesUpToFourTimes(failures: Int, seconds: Int) {
        #expect(configuration.handshakeTimeout(afterFailures: failures) == .seconds(seconds))
    }

    @Test func theDefaultsNeverGiveUpAndCapTheWaitAtHalfAMinute() {
        let defaults = WebSocketConnection.Configuration()
        #expect(defaults.retryPolicy.maximumAttempts == .max)
        #expect(defaults.retryDelay(after: .timedOut, failures: 1_000, randomUnit: 0) == .seconds(30))
        #expect(defaults.retryDelay(after: .timedOut, failures: 1, randomUnit: 1) == .milliseconds(500))
        #expect(defaults.pingInterval == .seconds(15))
        #expect(defaults.overflowPolicy == .refuseNew)
        #expect(defaults.retryDelay(after: .handshakeRejected(statusCode: 503, retryAfter: .seconds(3_600)),
                                    failures: 1, randomUnit: 0) == .seconds(300))
    }
}

@Suite(.timeLimit(.minutes(1)))
struct HeartbeatRunTests {
    private func openSocket() async throws -> ScriptedSocket {
        let server = ScriptedServer()
        let connecting = Task { try await server.connect(socketRequest) }
        let socket = try await server.nextSocket()
        socket.accept()
        _ = try await connecting.value
        return socket
    }

    @Test func itReportsTimedOutAfterTheLimitOfUnansweredPings() async throws {
        let clock = ManualClock()
        let socket = try await openSocket()
        socket.setAnswersPings(false)
        let beating = Task {
            await Heartbeat.run(
                on: socket,
                activity: SocketActivity(openedAt: .zero),
                every: .seconds(5),
                missedLimit: 3,
                stopwatch: Stopwatch(clock)
            )
        }
        for _ in 0..<4 {
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(5))
        }
        #expect(await beating.value == .timedOut)
        #expect(socket.pingCount == 3)
    }

    @Test func itReportsAPingThatFails() async throws {
        let clock = ManualClock()
        let socket = try await openSocket()
        socket.setAnswersPings(false)
        let beating = Task {
            await Heartbeat.run(
                on: socket,
                activity: SocketActivity(openedAt: .zero),
                every: .seconds(5),
                missedLimit: 3,
                stopwatch: Stopwatch(clock)
            )
        }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { socket.pingCount == 1 })
        socket.fail(with: .connectionFailed(.networkConnectionLost))
        #expect(await beating.value == .connectionFailed(.networkConnectionLost))
    }

    @Test func itEndsQuietlyWhenCancelled() async throws {
        let clock = ManualClock()
        let socket = try await openSocket()
        let beating = Task {
            await Heartbeat.run(
                on: socket,
                activity: SocketActivity(openedAt: .zero),
                every: .seconds(5),
                missedLimit: 3,
                stopwatch: Stopwatch(clock)
            )
        }
        await clock.waitForSleepers(count: 1)
        beating.cancel()
        #expect(await beating.value == nil)
        #expect(socket.pingCount == 0)
    }

    @Test func trafficStandsInForPings() async throws {
        let clock = ManualClock()
        let socket = try await openSocket()
        socket.setAnswersPings(false)
        let activity = SocketActivity(openedAt: .zero)
        let beating = Task {
            await Heartbeat.run(on: socket, activity: activity, every: .seconds(5), missedLimit: 1,
                                stopwatch: Stopwatch(clock))
        }
        for second in [4, 8, 12, 16] {
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(4))
            activity.messageReceived(at: .seconds(second))
        }
        #expect(socket.pingCount == 0)
        beating.cancel()
        #expect(await beating.value == nil)
    }

    @Test func aLatePongIsNoMissWhenTrafficCameMeanwhile() async throws {
        let clock = ManualClock()
        let socket = try await openSocket()
        socket.setAnswersPings(false)
        let activity = SocketActivity(openedAt: .zero)
        let beating = Task {
            await Heartbeat.run(on: socket, activity: activity, every: .seconds(5), missedLimit: 1,
                                stopwatch: Stopwatch(clock))
        }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { socket.pingCount == 1 })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3))
        activity.messageReceived(at: .seconds(8))
        clock.advance(by: .seconds(2))

        // The ping at 5 s timed out at 10 s, but a message came at 8 s: the socket is busy, not dead.
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(3)])
        beating.cancel()
        #expect(await beating.value == nil)
    }

    @Test func aWriteInProgressHoldsThePingsOffForItsAllowance() async throws {
        let clock = ManualClock()
        let socket = try await openSocket()
        socket.setAnswersPings(false)
        let activity = SocketActivity(openedAt: .zero)
        activity.writeStarted(at: .zero)
        let beating = Task {
            await Heartbeat.run(on: socket, activity: activity, every: .seconds(5), missedLimit: 2,
                                stopwatch: Stopwatch(clock))
        }
        // A write may hold the pings off for 2 × 5 seconds; then they come, and two missed ones end the socket.
        for _ in 0..<2 {
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(5))
        }
        #expect(socket.pingCount == 0)
        for _ in 0..<3 {
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(5))
        }
        #expect(await beating.value == .timedOut)
        #expect(socket.pingCount == 2)
    }

    @Test func aWriteThatFailedIsNoSignOfLife() {
        let activity = SocketActivity(openedAt: .seconds(1))
        activity.writeStarted(at: .seconds(2))
        activity.writeEnded(at: .seconds(3), wentThrough: false)
        #expect(activity.lastSignOfLife(at: .seconds(9), writeAllowance: .seconds(10)) == .seconds(1))
        activity.writeStarted(at: .seconds(4))
        activity.writeEnded(at: .seconds(5), wentThrough: true)
        #expect(activity.lastSignOfLife(at: .seconds(9), writeAllowance: .seconds(10)) == .seconds(5))
    }
}
