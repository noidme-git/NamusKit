import Foundation
@testable import NamusKitRealtime
import NamusKitCoreTesting
import Testing

/// The socket every relay connection runs on, over a task the test plays: when its handshake is done, and what the
/// server's answers and closes mean, which decide whether a connection tries again or closes for good.
@Suite(.timeLimit(.minutes(1)))
struct URLSessionWebSocketTests {
    let task = ScriptedSocketTask()
    let socket: URLSessionWebSocket

    init() {
        socket = URLSessionWebSocket(task: task)
    }

    /// Starts opening the socket, and returns once it waits for its handshake: the task started and pinged.
    func startOpening() async -> Task<Void, any Error> {
        let opening = Task { [socket] in try await socket.open() }
        #expect(await eventually { task.pingCount == 1 })
        return opening
    }

    /// Opens the socket, and returns it.
    func openSocket() async throws -> URLSessionWebSocket {
        let opening = await startOpening()
        task.open()
        try await opening.value
        return socket
    }

    // MARK: The handshake

    @Test func theHandshakeIsDoneWhenTheTaskSaysItOpened() async throws {
        let opening = await startOpening()
        task.open()
        try await opening.value
        #expect(task.cancellations.isEmpty)
    }

    @Test func theHandshakeIsDoneWhenTheFirstPingIsAnswered() async throws {
        let opening = await startOpening()
        task.answerPing()
        try await opening.value
        #expect(task.cancellations.isEmpty)
    }

    @Test(arguments: [
        (401, [String: String](), RealtimeError.handshakeRejected(statusCode: 401, retryAfter: nil)),
        (302, ["Location": "wss://elsewhere.example/socket"], .handshakeRejected(statusCode: 302, retryAfter: nil)),
        (503, ["Retry-After": "120"], .handshakeRejected(statusCode: 503, retryAfter: .seconds(120)))
    ])
    func aHandshakeAnsweredWithAnotherStatusIsRejectedWithIt(
        statusCode: Int,
        headers: [String: String],
        expected: RealtimeError
    ) async throws {
        let opening = await startOpening()
        task.fail(with: URLError(.badServerResponse), response: handshakeResponse(statusCode, headers: headers))

        let error = await #expect(throws: RealtimeError.self) { try await opening.value }
        #expect(error == expected)
        #expect(task.cancellations == [.normalClosure])
    }

    @Test func aFailureAfterTheSwitchToWebSocketIsTheTransfersError() async throws {
        let opening = await startOpening()
        task.fail(with: URLError(.networkConnectionLost), response: handshakeResponse(101))

        let error = await #expect(throws: RealtimeError.self) { try await opening.value }
        #expect(error == .connectionFailed(.networkConnectionLost))
    }

    @Test func aCancelledOpeningClosesTheTask() async throws {
        let opening = await startOpening()
        opening.cancel()

        let error = await #expect(throws: RealtimeError.self) { try await opening.value }
        #expect(error == .cancelled)
        #expect(task.cancellations == [.normalClosure])
    }

    @Test func aRedirectOnTheHandshakeIsNeverFollowed() async throws {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let url = try #require(socketRequest.url)
        let elsewhere = try #require(URL(string: "wss://elsewhere.example/socket"))
        let redirect = try #require(handshakeResponse(307, headers: ["Location": elsewhere.absoluteString]))
        let followed = await OpeningDelegate(opened: {}, failed: { _ in }, log: .disabled).urlSession(
            session,
            task: session.webSocketTask(with: url),
            willPerformHTTPRedirection: redirect,
            newRequest: URLRequest(url: elsewhere)
        )
        #expect(followed == nil)
    }

    // MARK: Messages and closes

    @Test func messagesGoOutAndComeInAsTheyWere() async throws {
        let socket = try await openSocket()
        try await socket.send(.text("hello"))
        try await socket.send(.binary(Data([1, 2])))
        #expect(task.sentMessages.map(Self.describe) == ["text hello", "data 2 bytes"])

        let receiving = Task { try await socket.receive() }
        #expect(await eventually { task.waitingReceiveCount == 1 })
        task.deliver(.string("welcome"))
        #expect(try await receiving.value == .text("welcome"))
    }

    @Test(arguments: [
        (4000, Data("going away".utf8), RealtimeError.closedByServer(code: 4000, reason: "going away")),
        (1001, Data(), .closedByServer(code: 1001, reason: nil)),
        (4001, Data([0xFF, 0xFE]), .closedByServer(code: 4001, reason: nil))
    ])
    func aServersCloseSaysItsCodeAndAReadableReason(code: Int, reason: Data, expected: RealtimeError) async throws {
        let socket = try await openSocket()
        let receiving = Task { try await socket.receive() }
        #expect(await eventually { task.waitingReceiveCount == 1 })
        let closeCode = try #require(URLSessionWebSocketTask.CloseCode(rawValue: code))
        task.fail(with: URLError(.networkConnectionLost), closeCode: closeCode, closeReason: reason)

        let error = await #expect(throws: RealtimeError.self) { try await receiving.value }
        #expect(error == expected)
    }

    @Test func onceClosedHereEveryFailureIsACancellation() async throws {
        let socket = try await openSocket()
        let receiving = Task { try await socket.receive() }
        #expect(await eventually { task.waitingReceiveCount == 1 })
        socket.close()
        socket.close()
        task.fail(with: URLError(.networkConnectionLost), closeCode: .goingAway)

        let error = await #expect(throws: RealtimeError.self) { try await receiving.value }
        #expect(error == .cancelled)
        #expect(task.cancellations == [.normalClosure])
    }

    @Test func aPingThatFailsSaysWhy() async throws {
        let socket = try await openSocket()
        let pinging = Task { try await socket.ping() }
        #expect(await eventually { task.pingCount == 2 })
        task.answerPing()
        task.answerPing(with: URLError(.timedOut))

        let error = await #expect(throws: RealtimeError.self) { try await pinging.value }
        #expect(error == .timedOut)
    }

    /// A task's message as text a test compares.
    static func describe(_ message: URLSessionWebSocketTask.Message) -> String {
        switch message {
        case .string(let text): "text \(text)"
        case .data(let data): "data \(data.count) bytes"
        @unknown default: "unknown"
        }
    }
}
