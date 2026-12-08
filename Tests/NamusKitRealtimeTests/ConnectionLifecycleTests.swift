import Foundation
@testable import NamusKitRealtime
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ConnectionLifecycleTests {
    @Test func aNewConnectionIsClosedUntilStarted() {
        let harness = Harness()
        #expect(harness.connection.state == .closed(.stopped))
        #expect(harness.server.sockets.isEmpty)
    }

    @Test func startingOpensASocketWithTheConnectionsRequest() async throws {
        let harness = Harness()
        await harness.connection.start()
        #expect(harness.connection.state == .connecting)

        let socket = try await harness.server.nextSocket()
        #expect(socket.request.url == socketRequest.url)
        socket.accept()
        await harness.connection.waitUntil(.open)
        #expect(socket.isOpen)
    }

    @Test func stateUpdatesStartWithTheCurrentStateAndFollowEachChange() async throws {
        let harness = Harness()
        var updates = harness.connection.stateUpdates().makeAsyncIterator()
        #expect(await updates.next() == .closed(.stopped))

        await harness.connection.start()
        #expect(await updates.next() == .connecting)
        let socket = try await harness.server.nextSocket()
        socket.accept()
        #expect(await updates.next() == .open)
        await harness.connection.stop()
        #expect(await updates.next() == .closed(.stopped))
    }

    @Test func everyStreamOfStatesFollowsTheConnection() async throws {
        let harness = Harness()
        var first = harness.connection.stateUpdates().makeAsyncIterator()
        var second = harness.connection.stateUpdates().makeAsyncIterator()
        await harness.connection.start()

        #expect(await first.next() == .closed(.stopped))
        #expect(await first.next() == .connecting)
        #expect(await second.next() == .closed(.stopped))
        #expect(await second.next() == .connecting)
    }

    @Test func startingWhileConnectingOrOpenDoesNothing() async throws {
        let harness = Harness()
        await harness.connection.start()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.accept()
        await harness.connection.waitUntil(.open)
        await harness.connection.start()

        #expect(harness.server.sockets.count == 1)
        #expect(harness.connection.state == .open)
    }

    @Test func stoppingClosesTheSocket() async throws {
        let harness = Harness()
        let socket = try await harness.open()
        await harness.connection.stop()

        #expect(harness.connection.state == .closed(.stopped))
        #expect(socket.isClosed)
    }

    @Test func stoppingWhileConnectingGivesUpTheAttempt() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.connection.stop()

        await waitUntil { socket.isClosed }
        socket.accept()
        #expect(harness.connection.state == .closed(.stopped))
    }

    @Test func stoppingWhileWaitingToRetryCancelsTheWait() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.fail(socket)
        await harness.connection.stop()

        await waitUntil { harness.clock.sleeperCount == 0 }
        #expect(harness.connection.state == .closed(.stopped))
        harness.clock.advance(by: .seconds(60))
        #expect(harness.server.sockets.count == 1)
    }

    @Test func aStoppedConnectionStartsAgainWithANewSocket() async throws {
        let harness = Harness()
        let first = try await harness.open()
        await harness.connection.stop()
        await harness.connection.start()

        let second = try await harness.server.nextSocket()
        second.accept()
        await harness.connection.waitUntil(.open)
        #expect(first !== second)
        #expect(first.isClosed)
    }

    @Test func stoppingAClosedConnectionKeepsTheReasonItClosed() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        socket.fail(with: .handshakeRejected(statusCode: 404, retryAfter: nil))
        let reason = RealtimeError.handshakeRejected(statusCode: 404, retryAfter: nil)
        await harness.connection.waitUntil(.closed(reason))

        await harness.connection.stop()
        #expect(harness.connection.state == .closed(reason))
    }

    @Test func droppingTheLastReferenceClosesTheSocketAndEndsTheMessages() async throws {
        let server = ScriptedServer()
        var connection: WebSocketConnection? = WebSocketConnection(
            request: socketRequest,
            connector: server,
            networkMonitor: nil,
            configuration: .testing,
            clock: ManualClock()
        )
        let messages = try #require(connection).messages()
        await connection?.start()
        let socket = try await server.nextSocket()
        socket.accept()
        await connection?.waitUntil(.open)

        connection = nil
        await waitUntil { socket.isClosed }
        var iterator = messages.makeAsyncIterator()
        #expect(await iterator.next() == nil)
    }

    @Test func theLogSaysWhatHappenedWithoutTheURL() async throws {
        let harness = Harness()
        _ = try await harness.open()
        await harness.connection.stop()

        let lines = harness.logs.entries.map(\.message)
        #expect(lines.contains { $0.contains("Open, after 0 failed attempt(s) in a row") })
        #expect(lines.allSatisfy { $0.contains("example.com") == false })
        #expect(harness.logs.entries.allSatisfy { $0.category == "realtime" })
    }

    @Test func theLogGivesAFailuresCodesButNotTheServersReason() async throws {
        let harness = Harness()
        await harness.connection.start()
        let refused = try await harness.server.nextSocket()
        await harness.fail(refused, with: .handshakeRejected(statusCode: 503, retryAfter: nil))
        harness.clock.advance(by: .seconds(1))
        let opened = try await harness.server.nextSocket()
        opened.accept()
        await harness.connection.waitUntil(.open)
        await harness.fail(opened, with: .closedByServer(code: 4000, reason: "account 1234 suspended"))

        let lines = harness.logs.entries.map(\.message)
        #expect(lines.contains { $0.contains("handshake rejected (status 503)") })
        #expect(lines.contains { $0.contains("closed by server (code 4000)") })
        #expect(lines.allSatisfy { $0.contains("1234") == false })
    }
}
