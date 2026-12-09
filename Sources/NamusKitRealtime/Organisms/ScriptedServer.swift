import Foundation
import Synchronization

/// A stand-in for a WebSocket server in tests: every socket a connection opens comes to it, and the test plays the
/// server's part.
///
/// Give it to a ``WebSocketConnection`` as its connector. Each socket the connection opens waits until the test accepts
/// it, or fails it; then the test delivers messages from the server, reads what the connection sent, and drops the
/// socket when it likes.
///
/// ```swift
/// @Test func aMessageSentBeforeOpeningGoesOutOnceOpen() async throws {
///     let server = ScriptedServer()
///     let connection = WebSocketConnection(request: request, connector: server, networkMonitor: nil)
///     await connection.start()
///     let sending = Task { try await connection.send(.text("hello")) }
///
///     let socket = try await server.nextSocket()
///     socket.accept()
///     try await sending.value
///     #expect(socket.sentMessages == [.text("hello")])
/// }
/// ```
public final class ScriptedServer: WebSocketConnector {
    private struct State {
        var sockets: [ScriptedSocket] = []
        var unclaimed: [ScriptedSocket] = []
        var claims: [CompletionSlot<ScriptedSocket>] = []
    }

    private let state = Mutex(State())

    /// Creates a server with no sockets yet.
    public init() {}

    /// Every socket a connection has opened or tried to open here, oldest first.
    public var sockets: [ScriptedSocket] {
        state.withLock { $0.sockets }
    }

    /// The next socket a connection opens here, waiting until one does.
    ///
    /// Each socket is returned once, in the order they were opened, so successive calls step through a connection's
    /// attempts.
    ///
    /// - Throws: ``RealtimeError/cancelled`` when the task is cancelled first.
    public func nextSocket() async throws(RealtimeError) -> ScriptedSocket {
        let claim = CompletionSlot<ScriptedSocket>()
        let ready: ScriptedSocket? = state.withLock { state in
            if !state.unclaimed.isEmpty {
                return state.unclaimed.removeFirst()
            }
            state.claims.append(claim)
            return nil
        }
        if let ready {
            return ready
        }
        return try await claim.value()
    }

    /// Opens a socket for `request`, waiting until the test accepts it or fails it.
    ///
    /// - Throws: The error the test failed the socket with, or ``RealtimeError/cancelled`` when the connection gave up
    ///   first; the socket then counts as closed.
    public func connect(_ request: URLRequest) async throws(RealtimeError) -> any WebSocket {
        let socket = ScriptedSocket(request: request)
        state.withLock { state in
            state.sockets.append(socket)
            while !state.claims.isEmpty {
                if state.claims.removeFirst().resolve(.success(socket)) {
                    return
                }
            }
            state.unclaimed.append(socket)
        }
        try await socket.waitForHandshake()
        return socket
    }
}
