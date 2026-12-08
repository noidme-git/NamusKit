import Foundation

/// What went wrong with a connection, a socket or a message.
///
/// Every error this kit throws is a `RealtimeError`, so a `catch` can match its cases directly. The cases carry no
/// message content, so an app can log them without leaking what was sent.
public enum RealtimeError: Error, Sendable, Hashable {
    /// The request's URL isn't an absolute `ws` or `wss` URL. Nothing was sent.
    case invalidURL

    /// The network route can't carry sockets now, as when a private route is still starting. Nothing was sent.
    case routeUnavailable

    /// The socket couldn't connect, or its connection dropped: there was no network, the server couldn't be found or
    /// reached, or the connection was lost. The code says which.
    case connectionFailed(URLError.Code)

    /// The server answered the opening handshake with an HTTP status instead of switching to WebSocket.
    ///
    /// `retryAfter` is how long the server asked the client to wait before trying again, when it sent a `Retry-After`
    /// header.
    case handshakeRejected(statusCode: Int, retryAfter: Duration?)

    /// The server closed the socket, with a close code (RFC 6455, section 7.4) and the reason it gave, if any.
    case closedByServer(code: Int, reason: String?)

    /// A message from the server was larger than the socket's maximum message size, which ends the socket.
    case messageTooLarge

    /// No answer came in time: to the opening handshake, to the authentication, or to the pings that check an open
    /// socket.
    case timedOut

    /// The authenticator couldn't authenticate a new socket. The connection tries again under its retry policy.
    case authenticationFailed

    /// The server refused the authentication, and trying again won't change that.
    ///
    /// Throw it from an ``Authenticator`` to close the connection instead of retrying, for example when the server
    /// says the account's credentials were revoked.
    case authenticationRejected

    /// The queue of messages waiting to be sent was full: the message was refused, or dropped to make room for a
    /// newer one, as the connection's ``WebSocketConnection/OverflowPolicy`` says.
    case queueFull

    /// The connection was stopped, or hasn't been started.
    case stopped

    /// The task was cancelled.
    case cancelled
}
