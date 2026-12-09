import Foundation
import Synchronization

/// Authenticates every new socket before it counts as open: an exchange of messages with the server, such as a
/// challenge in and a signed response out.
///
/// A ``WebSocketConnection`` runs its authenticator on each socket it opens: the first, every reconnect, and every
/// network handover. The socket carries the app's messages only once ``authenticate(_:)`` returns, and the connection
/// waits at most its ``WebSocketConnection/Configuration/authenticationTimeout`` for that.
///
/// ```swift
/// struct ChallengeAuthenticator: SocketAuthenticator {
///     let sign: @Sendable (String) async throws -> String
///
///     func authenticate(_ socket: PendingSocket) async throws {
///         guard case .text(let challenge) = try await socket.receive() else {
///             throw RealtimeError.authenticationFailed
///         }
///         try await socket.send(.text(try await sign(challenge)))
///         guard case .text("welcome") = try await socket.receive() else {
///             throw RealtimeError.authenticationRejected
///         }
///     }
/// }
/// ```
///
/// A server often keeps other state per socket, such as subscriptions. Restore it here too, after authenticating:
/// the connection moves its traffic to a new socket only once the authenticator returns, so a handover misses
/// nothing that the new socket was set up to receive.
///
/// What the authenticator throws decides what the connection does next. ``RealtimeError/authenticationRejected``
/// closes the connection, as trying again won't help. A failure of the socket itself, which ``PendingSocket`` throws,
/// counts as that failure. Any other error counts as ``RealtimeError/authenticationFailed``, and the connection tries
/// again under its retry policy.
public protocol SocketAuthenticator: Sendable {
    /// Authenticates a new socket, and returns once it may carry the app's messages.
    ///
    /// The connection cancels the task when the authentication timeout passes, when the device moves to another
    /// network, or when it stops, so return promptly when cancelled, and pass the cancellation on to what you await,
    /// such as a token fetch. The connection doesn't wait for an authenticator that ignores it: the attempt fails at
    /// the timeout, the socket is closed, and what the authenticator does after that has no effect.
    ///
    /// - Parameter socket: The new socket, open for this exchange only.
    func authenticate(_ socket: PendingSocket) async throws
}

/// A new socket while its ``SocketAuthenticator`` runs: open for the authentication's own messages, not yet for the
/// app's.
///
/// The authenticator sends and receives on it directly. A message it receives that isn't part of the authentication
/// can be passed on with ``forward(_:)``, so the app still gets it. Once the authenticator returns, the pending socket
/// is done with: its calls throw ``RealtimeError/cancelled``.
public struct PendingSocket: Sendable {
    /// The request the socket was opened with: the server's URL, and the headers sent with it.
    public let request: URLRequest

    private let socket: any WebSocket
    private let exchange: AuthenticationExchange

    init(socket: any WebSocket, request: URLRequest) {
        self.socket = socket
        self.request = request
        exchange = AuthenticationExchange()
    }

    /// Sends a message on the new socket, and returns once it's written.
    ///
    /// - Throws: How the socket failed, or ``RealtimeError/cancelled`` once the authentication is over.
    public func send(_ message: SocketMessage) async throws(RealtimeError) {
        try exchange.checkPending()
        try await socket.send(message)
    }

    /// The next message from the server on the new socket, waiting until one comes.
    ///
    /// - Throws: How the socket failed, or ``RealtimeError/cancelled`` once the authentication is over.
    public func receive() async throws(RealtimeError) -> SocketMessage {
        try exchange.checkPending()
        return try await socket.receive()
    }

    /// Passes a message that isn't part of the authentication on to the app.
    ///
    /// Forwarded messages reach the connection's ``WebSocketConnection/messages()`` in the order they were forwarded,
    /// ahead of those that come once the socket is open. They're dropped if the authentication fails.
    public func forward(_ message: SocketMessage) {
        exchange.forward(message)
    }

    /// Runs `authenticator` on this socket, turning what it throws into the error the connection acts on.
    func authenticate(with authenticator: any SocketAuthenticator) async throws(RealtimeError) {
        do {
            try await authenticator.authenticate(self)
        } catch let error as RealtimeError {
            throw error
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .authenticationFailed
        }
    }

    /// Ends the exchange, and returns the messages the authenticator forwarded, in order.
    func finish() -> [SocketMessage] {
        exchange.finish()
    }
}

/// A pending socket's shared state: whether its authentication is still going, and what was forwarded.
private final class AuthenticationExchange: Sendable {
    private struct State {
        var isFinished = false
        var forwarded: [SocketMessage] = []
    }

    private let state = Mutex(State())

    func checkPending() throws(RealtimeError) {
        let isFinished = state.withLock { $0.isFinished }
        if isFinished {
            throw .cancelled
        }
    }

    func forward(_ message: SocketMessage) {
        state.withLock { state in
            if !state.isFinished {
                state.forwarded.append(message)
            }
        }
    }

    func finish() -> [SocketMessage] {
        state.withLock { state in
            state.isFinished = true
            defer { state.forwarded = [] }
            return state.forwarded
        }
    }
}
