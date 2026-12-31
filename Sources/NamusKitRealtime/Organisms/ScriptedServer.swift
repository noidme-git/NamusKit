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
///
/// ``changeNetworkRoute()`` plays a change of network route, as a switchable route signals when a private switch is
/// turned on.
public final class ScriptedServer: WebSocketConnector {
    private struct State {
        var sockets: [ScriptedSocket] = []
        var unclaimed: [ScriptedSocket] = []
        var claims: [CompletionSlot<ScriptedSocket>] = []
        var routeWatchers: [UInt64: AsyncStream<Void>.Continuation] = [:]
        var lastRouteWatcherID: UInt64 = 0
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

    /// Signals a change of network route to every connection using the server, as a switchable route does when its
    /// switch changes.
    public func changeNetworkRoute() {
        // Outside the lock, which a watcher that stops takes, so one can stop while a change is on its way to it. Every
        // change is the same signal, so they need no order between them.
        let watchers = state.withLock { Array($0.routeWatchers.values) }
        for watcher in watchers {
            watcher.yield()
        }
    }

    /// The changes of network route the test plays with ``changeNetworkRoute()``, from now on.
    public func networkRouteChanges() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = state.withLock { state in
            state.lastRouteWatcherID += 1
            state.routeWatchers[state.lastRouteWatcherID] = continuation
            return state.lastRouteWatcherID
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.routeWatchers.removeValue(forKey: id) }
        }
        return stream
    }
}
