import Foundation
@testable import NamusKitRealtime
import NamusKitCoreTesting
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ScriptedServerTests {
    @Test func socketsComeInTheOrderTheyWereOpened() async throws {
        let server = ScriptedServer()
        let first = Task { try await server.connect(socketRequest) }
        let firstSocket = try await server.nextSocket()
        let second = Task { try await server.connect(socketRequest) }
        let secondSocket = try await server.nextSocket()
        firstSocket.accept()
        secondSocket.accept()

        #expect(try await first.value as? ScriptedSocket === firstSocket)
        #expect(try await second.value as? ScriptedSocket === secondSocket)
        #expect(server.sockets.count == 2)
    }

    @Test func aSocketAcceptedBeforeTheConnectorWaitsStillOpens() async throws {
        let server = ScriptedServer()
        let waitingForSocket = Task { try await server.nextSocket() }
        let connecting = Task { try await server.connect(socketRequest) }
        let socket = try await waitingForSocket.value
        socket.accept()
        _ = try await connecting.value
        #expect(socket.isOpen)
    }

    @Test func aFailedHandshakeThrowsTheFailure() async throws {
        let server = ScriptedServer()
        let connecting = Task { try await server.connect(socketRequest) }
        let socket = try await server.nextSocket()
        socket.fail(with: .handshakeRejected(statusCode: 503, retryAfter: .seconds(3)))

        await #expect(throws: RealtimeError.handshakeRejected(statusCode: 503, retryAfter: .seconds(3))) {
            _ = try await connecting.value
        }
        #expect(socket.isOpen == false)
    }

    @Test func aConnectionGivingUpClosesTheSocket() async throws {
        let server = ScriptedServer()
        let connecting = Task { try await server.connect(socketRequest) }
        let socket = try await server.nextSocket()
        connecting.cancel()

        await #expect(throws: RealtimeError.cancelled) {
            _ = try await connecting.value
        }
        #expect(socket.isClosed)
    }

    @Test func aReaderCanStopWhileARouteChangeIsHandedToIt() async {
        let server = ScriptedServer()
        #expect(await readerStops(reading: server.networkRouteChanges()) { server.changeNetworkRoute() })
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ScriptedSocketTests {
    private func openSocket() async throws -> ScriptedSocket {
        let server = ScriptedServer()
        let connecting = Task { try await server.connect(socketRequest) }
        let socket = try await server.nextSocket()
        socket.accept()
        _ = try await connecting.value
        return socket
    }

    @Test func deliveredMessagesAreReceivedInOrder() async throws {
        let socket = try await openSocket()
        socket.deliver(.text("a"))
        socket.deliver(.text("b"))
        #expect(try await socket.receive() == .text("a"))
        #expect(try await socket.receive() == .text("b"))
    }

    @Test func aReceiveWaitsForTheNextDelivery() async throws {
        let socket = try await openSocket()
        let receiving = Task { try await socket.receive() }
        socket.deliver(.binary(Data([1])))
        #expect(try await receiving.value == .binary(Data([1])))
    }

    @Test func messagesDeliveredBeforeAFailureAreReceivedFirst() async throws {
        let socket = try await openSocket()
        socket.deliver(.text("last words"))
        socket.fail(with: .closedByServer(code: 1001, reason: nil))

        #expect(try await socket.receive() == .text("last words"))
        await #expect(throws: RealtimeError.closedByServer(code: 1001, reason: nil)) {
            _ = try await socket.receive()
        }
        await #expect(throws: RealtimeError.closedByServer(code: 1001, reason: nil)) {
            try await socket.send(.text("too late"))
        }
    }

    @Test func sentMessagesAreRecordedAndHandedOutOnce() async throws {
        let socket = try await openSocket()
        let watching = Task { try await socket.nextSentMessage() }
        try await socket.send(.text("one"))
        try await socket.send(.text("two"))

        #expect(try await watching.value == .text("one"))
        #expect(try await socket.nextSentMessage() == .text("two"))
        #expect(socket.sentMessages == [.text("one"), .text("two")])
    }

    @Test func pingsAreAnsweredUntilToldOtherwise() async throws {
        let socket = try await openSocket()
        try await socket.ping()
        socket.setAnswersPings(false)
        let pinging = Task { try await socket.ping() }
        #expect(await eventually { socket.pingCount == 2 })
        #expect(socket.answersPings == false)

        socket.setAnswersPings(true)
        try await pinging.value
        #expect(socket.pingCount == 2)
    }

    @Test func closingFailsEveryPendingCallWithCancelled() async throws {
        let socket = try await openSocket()
        socket.setAnswersPings(false)
        let receiving = Task { try await socket.receive() }
        let pinging = Task { try await socket.ping() }
        #expect(await eventually { socket.pingCount == 1 })
        socket.close()

        await #expect(throws: RealtimeError.cancelled) {
            _ = try await receiving.value
        }
        await #expect(throws: RealtimeError.cancelled) {
            try await pinging.value
        }
        #expect(socket.isClosed)
        #expect(socket.isOpen == false)
    }

    @Test func aHeldWriteWaitsUntilTheTestFinishesIt() async throws {
        let socket = try await openSocket()
        socket.setHoldsSends(true)
        let sending = Task { try await socket.send(.text("held")) }
        #expect(try await socket.nextHeldSend() == .text("held"))
        #expect(socket.heldSendCount == 1)
        #expect(socket.sentMessages.isEmpty)

        socket.completeHeldSend()
        try await sending.value
        #expect(socket.sentMessages == [.text("held")])
        #expect(socket.heldSendCount == 0)
    }

    @Test func aHeldWriteTheTestFailsThrowsWithoutCountingAsSent() async throws {
        let socket = try await openSocket()
        socket.setHoldsSends(true)
        let sending = Task { try await socket.send(.text("refused")) }
        _ = try await socket.nextHeldSend()

        socket.failHeldSend(with: .messageTooLarge)
        await #expect(throws: RealtimeError.messageTooLarge) {
            try await sending.value
        }
        #expect(socket.sentMessages.isEmpty)
        #expect(socket.isOpen)
    }

    @Test func holdingNoLongerFinishesEveryHeldWrite() async throws {
        let socket = try await openSocket()
        socket.setHoldsSends(true)
        let first = Task { try await socket.send(.text("1")) }
        _ = try await socket.nextHeldSend()
        let second = Task { try await socket.send(.text("2")) }
        _ = try await socket.nextHeldSend()

        socket.setHoldsSends(false)
        try await first.value
        try await second.value
        try await socket.send(.text("3"))
        #expect(socket.sentMessages == [.text("1"), .text("2"), .text("3")])
    }

    @Test func closingFailsAHeldWrite() async throws {
        let socket = try await openSocket()
        socket.setHoldsSends(true)
        let sending = Task { try await socket.send(.text("held")) }
        _ = try await socket.nextHeldSend()

        socket.close()
        await #expect(throws: RealtimeError.cancelled) {
            try await sending.value
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
struct ScriptedNetworkMonitorTests {
    @Test func aStreamStartsWithThePathSetLastAndFollowsTheChanges() async {
        let monitor = ScriptedNetworkMonitor(path: .homeWiFi)
        monitor.setPath(.cellular)
        var paths = monitor.pathUpdates().makeAsyncIterator()
        monitor.setPath(.unavailable)

        #expect(await paths.next() == .cellular)
        #expect(await paths.next() == .unavailable)
        #expect(monitor.watcherCount == 1)
    }

    @Test func aReaderCanStopWhileAPathIsHandedToIt() async {
        let monitor = ScriptedNetworkMonitor(path: .homeWiFi)
        #expect(await readerStops(reading: monitor.pathUpdates()) { monitor.setPath(.cellular) })
        #expect(monitor.watcherCount == 0)
    }
}
