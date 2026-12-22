import Foundation

/// One open WebSocket: it carries messages both ways until it closes, and is never opened again.
///
/// A ``WebSocketConnection`` runs over a series of sockets, opening a new one for each attempt and each network
/// handover. ``URLSessionWebSocketConnector`` makes real ones; ``ScriptedServer`` makes ones a test drives.
///
/// Every call returns promptly when its task is cancelled, throwing ``RealtimeError/cancelled``: a cancelled
/// ``receive()`` leaves the message it would have got for the next call, and a cancelled ``send(_:)`` may still write
/// its message. After the socket fails or closes, every pending and later call throws: the failure, or
/// ``RealtimeError/cancelled`` once ``close()`` was called.
public protocol WebSocket: Sendable {
    /// Sends a message, and returns once it's written: handed to the system to send, which doesn't mean the server
    /// has it yet.
    ///
    /// - Throws: How the socket failed, when it did before the message was written.
    func send(_ message: SocketMessage) async throws(RealtimeError)

    /// The next message from the server, waiting until one comes.
    ///
    /// - Throws: How the socket failed, once the messages that came before the failure have been received.
    func receive() async throws(RealtimeError) -> SocketMessage

    /// Pings the server, and returns once its pong comes back.
    ///
    /// - Throws: How the socket failed, when it did before the pong came.
    func ping() async throws(RealtimeError)

    /// Closes the socket with a normal closure. Calling it again does nothing.
    func close()
}

/// Opens the sockets a connection runs on: a new one for every attempt and every network handover.
///
/// The connector is where a socket's network route, its maximum message size and any per-socket headers are decided.
/// To add a fresh credential to every socket's opening request, wrap a connector in one of your own that sets the
/// header and passes the request on, and passes the wrapped connector's ``networkRouteChanges()`` on too.
public protocol WebSocketConnector: Sendable {
    /// Opens a socket for `request`, and returns it once the opening handshake is done.
    ///
    /// The caller times the handshake out by cancelling the task, so the call must return promptly when its task is
    /// cancelled, throwing ``RealtimeError/cancelled``, and leave nothing open behind it.
    ///
    /// - Parameter request: The opening handshake's request: a `ws` or `wss` URL, and any headers.
    /// - Returns: The open socket.
    /// - Throws: Why the socket couldn't be opened, such as ``RealtimeError/handshakeRejected(statusCode:retryAfter:)``
    ///   or ``RealtimeError/connectionFailed(_:)``.
    func connect(_ request: URLRequest) async throws(RealtimeError) -> any WebSocket

    /// A signal each time the sockets this connector opened must leave the network route they took, such as when a
    /// private switch is turned on: a connection closes them at once, and opens a socket on the route as it is then.
    ///
    /// Each call makes a new stream of the changes from then on. A connector on a `NetworkRoute` passes on the
    /// route's `changes()`; one whose sockets always take the same way returns a stream that ends at once.
    func networkRouteChanges() -> AsyncStream<Void>
}
