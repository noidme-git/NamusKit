import Foundation
import NamusKitAPI
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ReconnectTests {
    // MARK: Backoff

    @Test func afterADropItWaitsTheFirstBackoffThenReconnects() async throws {
        let harness = Harness()
        let first = try await harness.open()
        await harness.fail(first, with: .closedByServer(code: 1001, reason: "restarting"))

        #expect(harness.connection.state.retryReason == .closedByServer(code: 1001, reason: "restarting"))
        #expect(harness.clock.pendingWaits == [.seconds(1)])
        #expect(first.isClosed)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        await harness.connection.waitUntil(.open)
    }

    @Test func theWaitsGrowWithEachFailedAttemptUpToTheMaximum() async throws {
        let harness = Harness()
        await harness.connection.start()
        var waits: [Duration] = []
        for _ in 1...5 {
            let socket = try await harness.server.nextSocket()
            await harness.fail(socket)
            waits.append(contentsOf: harness.clock.pendingWaits)
            harness.clock.advance(by: harness.clock.pendingWaits[0])
        }
        #expect(waits == [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(8)])
    }

    @Test func theCountStartsAgainOnceASocketOpens() async throws {
        let harness = Harness()
        await harness.connection.start()
        let failing = try await harness.server.nextSocket()
        await harness.fail(failing)
        harness.clock.advance(by: .seconds(1))
        let failingAgain = try await harness.server.nextSocket()
        await harness.fail(failingAgain)
        #expect(harness.clock.pendingWaits == [.seconds(2)])
        harness.clock.advance(by: .seconds(2))
        let opened = try await harness.server.nextSocket()
        opened.accept()
        await harness.connection.waitUntil(.open)
        harness.clock.advance(by: .seconds(30))

        await harness.fail(opened)
        #expect(harness.clock.pendingWaits == [.seconds(1)])
    }

    @Test func aServerThatAcceptsAndThenDropsEverySocketMeetsGrowingWaits() async throws {
        let harness = Harness()
        await harness.connection.start()
        var waits: [Duration] = []
        for _ in 1...5 {
            let socket = try await harness.server.nextSocket()
            socket.accept()
            await harness.connection.waitUntil(.open)
            harness.clock.advance(by: .seconds(29))
            await harness.fail(socket, with: .closedByServer(code: 1011, reason: nil))
            waits.append(contentsOf: harness.clock.pendingWaits)
            harness.clock.advance(by: harness.clock.pendingWaits[0])
        }
        #expect(waits == [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(8)])
    }

    @Test func aDropOnceTheSocketHasHeldStartsTheCountAgain() async throws {
        let harness = Harness()
        let first = try await harness.open()
        await harness.fail(first)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        await harness.connection.waitUntil(.open)

        harness.clock.advance(by: .seconds(30))
        await harness.fail(second)
        #expect(harness.clock.pendingWaits == [.seconds(1)])
    }

    @Test func dropsBeforeHoldingCountTowardsTheMaximumAttempts() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.retryPolicy.maximumAttempts = 2
        let harness = Harness(configuration: configuration)
        let first = try await harness.open()
        await harness.fail(first)
        harness.clock.advance(by: .seconds(1))
        let second = try await harness.server.nextSocket()
        second.accept()
        await harness.connection.waitUntil(.open)

        second.fail(with: .connectionFailed(.networkConnectionLost))
        await harness.connection.waitUntil(.closed(.connectionFailed(.networkConnectionLost)))
    }

    @Test func jitterTakesUpToItsShareOffEachWait() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.retryPolicy.backoff.initialDelay = .seconds(10)
        configuration.retryPolicy.backoff.maximumDelay = .seconds(10)
        configuration.retryPolicy.backoff.jitter = 0.5
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        for _ in 1...5 {
            let socket = try await harness.server.nextSocket()
            await harness.fail(socket)
            let wait = try #require(harness.clock.pendingWaits.first)
            #expect(wait >= .seconds(5) && wait <= .seconds(10))
            harness.clock.advance(by: wait)
        }
    }

    @Test func waitingToRetryCarriesTheDateOfTheNextAttempt() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        let before = Date.now
        await harness.fail(socket)
        let after = Date.now

        let date = try #require(harness.connection.state.retryDate)
        #expect(date >= before.addingTimeInterval(1))
        #expect(date <= after.addingTimeInterval(1))
    }

    @Test func startingWhileWaitingTriesAtOnce() async throws {
        let harness = Harness()
        await harness.connection.start()
        let failing = try await harness.server.nextSocket()
        await harness.fail(failing)

        await harness.connection.start()
        let second = try await harness.server.nextSocket()
        #expect(harness.connection.state == .connecting)
        #expect(await eventually { harness.clock.pendingWaits == [.seconds(30)] })
        second.accept()
        await harness.connection.waitUntil(.open)
    }

    // MARK: Giving up

    @Test func itClosesOnceTheMaximumAttemptsInARowHaveFailed() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.retryPolicy.maximumAttempts = 2
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        let failing = try await harness.server.nextSocket()
        await harness.fail(failing)
        harness.clock.advance(by: .seconds(1))
        let sending = Task { try await harness.connection.send(.text("waiting")) }
        #expect(await eventually { await harness.connection.waitingMessageCount == 1 })

        let last = try await harness.server.nextSocket()
        last.fail(with: .connectionFailed(.cannotConnectToHost))
        await harness.connection.waitUntil(.closed(.connectionFailed(.cannotConnectToHost)))
        await #expect(throws: RealtimeError.connectionFailed(.cannotConnectToHost)) {
            try await sending.value
        }
        #expect(harness.server.sockets.count == 2)
    }

    @Test(arguments: [401, 403, 404, 426, 501, 505])
    func aHandshakeRefusedWithAStatusNotWorthRetryingCloses(statusCode: Int) async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        let refusal = RealtimeError.handshakeRejected(statusCode: statusCode, retryAfter: nil)
        socket.fail(with: refusal)

        await harness.connection.waitUntil(.closed(refusal))
        #expect(harness.clock.sleeperCount == 0)
    }

    @Test(arguments: [408, 429, 500, 502, 503, 504, 511, 520, 530])
    func aHandshakeRefusedWithAStatusWorthRetryingIsRetried(statusCode: Int) async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.fail(socket, with: .handshakeRejected(statusCode: statusCode, retryAfter: nil))

        #expect(harness.clock.pendingWaits == [.seconds(1)])
    }

    @Test func aRetryAfterLongerThanTheBackoffSetsTheWait() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.fail(socket, with: .handshakeRejected(statusCode: 503, retryAfter: .seconds(20)))

        #expect(harness.clock.pendingWaits == [.seconds(20)])
    }

    @Test func aRetryAfterShorterThanTheBackoffLeavesTheBackoff() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.retryPolicy.backoff.initialDelay = .seconds(5)
        let harness = Harness(configuration: configuration)
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.fail(socket, with: .handshakeRejected(statusCode: 429, retryAfter: .seconds(2)))

        #expect(harness.clock.pendingWaits == [.seconds(5)])
    }

    @Test func aRetryAfterLongerThanThePolicyAllowsWaitsTheLongestItAllows() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.fail(socket, with: .handshakeRejected(statusCode: 503, retryAfter: .seconds(600)))

        #expect(harness.clock.pendingWaits == [.seconds(300)])
    }

    @Test func aFinalCloseCodeCloses() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.nonRetryableCloseCodes = [4001]
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()
        socket.fail(with: .closedByServer(code: 4001, reason: nil))

        await harness.connection.waitUntil(.closed(.closedByServer(code: 4001, reason: nil)))
    }

    @Test func anyOtherCloseCodeIsRetried() async throws {
        var configuration = WebSocketConnection.Configuration.testing
        configuration.nonRetryableCloseCodes = [4001]
        let harness = Harness(configuration: configuration)
        let socket = try await harness.open()
        await harness.fail(socket, with: .closedByServer(code: 1011, reason: nil))

        #expect(harness.connection.state.retryReason == .closedByServer(code: 1011, reason: nil))
    }

    @Test(arguments: [
        RealtimeError.invalidURL,
        .authenticationRejected,
        .connectionFailed(.badURL),
        .connectionFailed(.unsupportedURL),
        .connectionFailed(.appTransportSecurityRequiresSecureConnection)
    ])
    func aFailureThatWouldHappenAgainCloses(failure: RealtimeError) async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.fail(with: failure)

        await harness.connection.waitUntil(.closed(failure))
    }

    @Test(arguments: [
        RealtimeError.routeUnavailable,
        .connectionFailed(.notConnectedToInternet),
        .connectionFailed(.cannotFindHost),
        .connectionFailed(.secureConnectionFailed),
        .messageTooLarge,
        .timedOut,
        .authenticationFailed
    ])
    func aFailureThatMayPassIsRetried(failure: RealtimeError) async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.fail(socket, with: failure)

        #expect(harness.connection.state.retryReason == failure)
    }

    @Test func startingAgainAfterGivingUpTriesAfresh() async throws {
        let harness = Harness()
        await harness.connection.start()
        let refused = try await harness.server.nextSocket()
        refused.fail(with: .handshakeRejected(statusCode: 401, retryAfter: nil))
        await harness.connection.waitUntil(.closed(.handshakeRejected(statusCode: 401, retryAfter: nil)))

        await harness.connection.start()
        let fresh = try await harness.server.nextSocket()
        await harness.fail(fresh)
        #expect(harness.clock.pendingWaits == [.seconds(1)])
    }
}
