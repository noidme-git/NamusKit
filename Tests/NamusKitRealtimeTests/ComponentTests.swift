import Foundation
import NamusKitAPI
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
            #expect(outbox.add(item, isBounded: true).isEmpty)
        }
        #expect(outbox.takeFirst() == Item(id: 1))
        #expect(outbox.takeFirst() == Item(id: 2))
        #expect(outbox.count == 1)
    }

    @Test func whenFullAndRefusingTheNewMessageIsTurnedAway() {
        var outbox = Outbox<Item>(capacity: 2, overflowPolicy: .refuseNew)
        _ = outbox.add(Item(id: 1), isBounded: true)
        _ = outbox.add(Item(id: 2), isBounded: true)
        #expect(outbox.add(Item(id: 3), isBounded: true) == items(3))
        #expect(outbox.removeAll() == items(1, 2))
    }

    @Test func whenFullAndDroppingTheOldestMakesRoom() {
        var outbox = Outbox<Item>(capacity: 2, overflowPolicy: .dropOldest)
        _ = outbox.add(Item(id: 1), isBounded: true)
        _ = outbox.add(Item(id: 2), isBounded: true)
        #expect(outbox.add(Item(id: 3), isBounded: true) == items(1))
        #expect(outbox.removeAll() == items(2, 3))
    }

    @Test func whileUnboundedEveryMessageIsTaken() {
        var outbox = Outbox<Item>(capacity: 1, overflowPolicy: .refuseNew)
        for item in items(1, 2, 3) {
            #expect(outbox.add(item, isBounded: false).isEmpty)
        }
        #expect(outbox.count == 3)
    }

    @Test func overTheBoundDroppingTheOldestComesBackDownToIt() {
        var outbox = Outbox<Item>(capacity: 2, overflowPolicy: .dropOldest)
        for item in items(1, 2, 3, 4) {
            _ = outbox.add(item, isBounded: false)
        }
        #expect(outbox.add(Item(id: 5), isBounded: true) == items(1, 2, 3))
        #expect(outbox.removeAll() == items(4, 5))
    }

    @Test func aMessagePutBackGoesFirst() {
        var outbox = Outbox<Item>(capacity: 10, overflowPolicy: .refuseNew)
        _ = outbox.add(Item(id: 2), isBounded: true)
        outbox.putBack(Item(id: 1))
        #expect(outbox.removeAll() == items(1, 2))
    }

    @Test func aMessageCanBeTakenOutByItsID() {
        var outbox = Outbox<Item>(capacity: 10, overflowPolicy: .refuseNew)
        for item in items(1, 2, 3) {
            _ = outbox.add(item, isBounded: true)
        }
        #expect(outbox.remove(id: 2) == Item(id: 2))
        #expect(outbox.remove(id: 2) == nil)
        #expect(outbox.removeAll() == items(1, 3))
    }

    @Test func theCapacityIsAtLeastOne() {
        var outbox = Outbox<Item>(capacity: 0, overflowPolicy: .refuseNew)
        #expect(outbox.add(Item(id: 1), isBounded: true).isEmpty)
        #expect(outbox.add(Item(id: 2), isBounded: true) == items(2))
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
        #expect(configuration.retryDelay(after: rejected(301), failures: 1, randomUnit: 0) == nil)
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
    func theOpenTimeoutDoublesUpToFourTimes(failures: Int, seconds: Int) {
        #expect(configuration.openTimeout(afterFailures: failures) == .seconds(seconds))
    }

    @Test func theDefaultsNeverGiveUpAndCapTheWaitAtHalfAMinute() {
        let defaults = WebSocketConnection.Configuration()
        #expect(defaults.retryPolicy.maximumAttempts == .max)
        #expect(defaults.retryDelay(after: .timedOut, failures: 1_000, randomUnit: 0) == .seconds(30))
        #expect(defaults.retryDelay(after: .timedOut, failures: 1, randomUnit: 1) == .milliseconds(500))
        #expect(defaults.heartbeatInterval == .seconds(15))
        #expect(defaults.overflowPolicy == .refuseNew)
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
            await Heartbeat.run(on: socket, every: .seconds(5), missedLimit: 3, timeline: Timeline(clock))
        }
        for _ in 0..<4 {
            await clock.waitForSleepers(1)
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
            await Heartbeat.run(on: socket, every: .seconds(5), missedLimit: 3, timeline: Timeline(clock))
        }
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(5))
        await waitUntil { socket.pingCount == 1 }
        socket.fail(with: .connectionFailed(.networkConnectionLost))
        #expect(await beating.value == .connectionFailed(.networkConnectionLost))
    }

    @Test func itEndsQuietlyWhenCancelled() async throws {
        let clock = ManualClock()
        let socket = try await openSocket()
        let beating = Task {
            await Heartbeat.run(on: socket, every: .seconds(5), missedLimit: 3, timeline: Timeline(clock))
        }
        await clock.waitForSleepers(1)
        beating.cancel()
        #expect(await beating.value == nil)
        #expect(socket.pingCount == 0)
    }
}
