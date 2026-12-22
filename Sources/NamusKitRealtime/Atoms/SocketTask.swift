import Foundation
import NamusKitCore

/// The task a ``URLSessionWebSocket`` runs on: a `URLSessionWebSocketTask` in an app, a scripted one in tests, so the
/// socket's handshake, its closing and what its failures mean are tested without a network.
protocol SocketTask: Sendable {
    /// The answer to the opening handshake, once one came.
    var response: URLResponse? { get }
    /// The code the server closed with; `.invalid` until it does.
    var closeCode: URLSessionWebSocketTask.CloseCode { get }
    /// What the server gave as its reason for closing, if anything.
    var closeReason: Data? { get }

    /// Starts the opening handshake, following no redirect: `opened` hears that the server switched to WebSocket,
    /// and `failed` how the task failed.
    ///
    /// - Parameter log: Where a redirect it doesn't follow is logged.
    func start(opened: @escaping @Sendable () -> Void, failed: @escaping @Sendable (any Error) -> Void, log: Log)

    /// Pings the server; the handler hears the pong, or why none came.
    func sendPing(pongReceiveHandler: @escaping @Sendable ((any Error)?) -> Void)

    /// Writes a message; the handler hears that it's written, or why it isn't.
    func send(_ message: URLSessionWebSocketTask.Message, completionHandler: @escaping @Sendable ((any Error)?) -> Void)

    /// Receives the next message; the handler hears it, or why none came.
    func receive(completionHandler: @escaping @Sendable (Result<URLSessionWebSocketTask.Message, any Error>) -> Void)

    /// Closes the socket with `closeCode`.
    func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?)
}
