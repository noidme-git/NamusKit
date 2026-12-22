import Foundation
import NamusKitCore
@testable import NamusKitRealtime
import Synchronization

/// A socket task a test plays, under a ``URLSessionWebSocket``: it keeps every call the socket makes, and the test
/// answers each, as the server and the system would.
final class ScriptedSocketTask: SocketTask {
    private typealias Completion = @Sendable ((any Error)?) -> Void
    private typealias Reception = @Sendable (Result<URLSessionWebSocketTask.Message, any Error>) -> Void

    private struct State {
        var response: URLResponse?
        var closeCode: URLSessionWebSocketTask.CloseCode = .invalid
        var closeReason: Data?
        var opened: (@Sendable () -> Void)?
        var failed: (@Sendable (any Error) -> Void)?
        var pings: [Completion] = []
        var pingCount = 0
        var sent: [URLSessionWebSocketTask.Message] = []
        var receptions: [Reception] = []
        var cancellations: [URLSessionWebSocketTask.CloseCode] = []
    }

    private let state = Mutex(State())

    // MARK: What the socket sees

    var response: URLResponse? {
        state.withLock { $0.response }
    }

    var closeCode: URLSessionWebSocketTask.CloseCode {
        state.withLock { $0.closeCode }
    }

    var closeReason: Data? {
        state.withLock { $0.closeReason }
    }

    func start(opened: @escaping @Sendable () -> Void, failed: @escaping @Sendable (any Error) -> Void, log: Log) {
        state.withLock { state in
            state.opened = opened
            state.failed = failed
        }
    }

    func sendPing(pongReceiveHandler: @escaping @Sendable ((any Error)?) -> Void) {
        state.withLock { state in
            state.pings.append(pongReceiveHandler)
            state.pingCount += 1
        }
    }

    func send(
        _ message: URLSessionWebSocketTask.Message,
        completionHandler: @escaping @Sendable ((any Error)?) -> Void
    ) {
        state.withLock { $0.sent.append(message) }
        completionHandler(nil)
    }

    func receive(completionHandler: @escaping @Sendable (Result<URLSessionWebSocketTask.Message, any Error>) -> Void) {
        state.withLock { $0.receptions.append(completionHandler) }
    }

    func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?) {
        state.withLock { $0.cancellations.append(closeCode) }
    }

    // MARK: What the test sees and does

    /// How many pings the socket has sent.
    var pingCount: Int {
        state.withLock { $0.pingCount }
    }

    /// How many receives wait for a message.
    var waitingReceiveCount: Int {
        state.withLock { $0.receptions.count }
    }

    /// The messages the socket sent, in order.
    var sentMessages: [URLSessionWebSocketTask.Message] {
        state.withLock { $0.sent }
    }

    /// The close codes the socket cancelled the task with, in order.
    var cancellations: [URLSessionWebSocketTask.CloseCode] {
        state.withLock { $0.cancellations }
    }

    /// Says the handshake is done, as the task's delegate hears it.
    func open() {
        state.withLock { $0.opened }?()
    }

    /// Answers the oldest ping waiting: a pong, or `error`.
    func answerPing(with error: (any Error)? = nil) {
        let ping = state.withLock { $0.pings.isEmpty ? nil : $0.pings.removeFirst() }
        ping?(error)
    }

    /// Gives the oldest receive waiting `message`.
    func deliver(_ message: URLSessionWebSocketTask.Message) {
        let reception = state.withLock { $0.receptions.isEmpty ? nil : $0.receptions.removeFirst() }
        reception?(.success(message))
    }

    /// Fails the task with `error`, as the system does once the handshake is answered with `response` or the server
    /// closes with `closeCode` and `closeReason`: the delegate hears it, and every ping and receive waiting fails.
    func fail(
        with error: any Error,
        response: URLResponse? = nil,
        closeCode: URLSessionWebSocketTask.CloseCode = .invalid,
        closeReason: Data? = nil
    ) {
        let (failed, pings, receptions) = state.withLock { state in
            state.response = response ?? state.response
            state.closeCode = closeCode
            state.closeReason = closeReason
            defer {
                state.pings = []
                state.receptions = []
            }
            return (state.failed, state.pings, state.receptions)
        }
        failed?(error)
        pings.forEach { $0(error) }
        receptions.forEach { $0(.failure(error)) }
    }
}

/// An answer to the opening handshake with `statusCode` and `headers`.
func handshakeResponse(_ statusCode: Int, headers: [String: String] = [:]) -> HTTPURLResponse? {
    socketRequest.url.flatMap {
        HTTPURLResponse(url: $0, statusCode: statusCode, httpVersion: "HTTP/1.1", headerFields: headers)
    }
}
