import Foundation
import NamusKitCoreTesting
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

        #expect(await eventually { socket.isClosed })
        socket.accept()
        #expect(harness.connection.state == .closed(.stopped))
    }

    @Test func stoppingWhileWaitingToRetryCancelsTheWait() async throws {
        let harness = Harness()
        await harness.connection.start()
        let socket = try await harness.server.nextSocket()
        await harness.fail(socket)
        await harness.connection.stop()

        #expect(await eventually { harness.clock.sleeperCount == 0 })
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
        #expect(await eventually { socket.isClosed })
        var iterator = messages.makeAsyncIterator()
        #expect(await iterator.next() == nil)
    }
}
