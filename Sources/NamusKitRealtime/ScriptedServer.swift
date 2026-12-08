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

/// A socket opened on a ``ScriptedServer``: the connection uses it as a ``WebSocket``, and the test plays the server
/// through it.
///
/// It answers pings at once unless told otherwise, delivers the messages the test gives it in order, and records what
/// the connection sends. A socket the test fails, or the connection closes, fails every pending and later call.
public final class ScriptedSocket: WebSocket {
    /// The request the connection opened the socket with.
    public let request: URLRequest

    private struct State {
        var isAccepted = false
        var failure: RealtimeError?
        var isClosed = false
        var handshake: CompletionSlot<Void>?
        var inbox: [SocketMessage] = []
        var receivers: [CompletionSlot<SocketMessage>] = []
        var sent: [SocketMessage] = []
        var sentHandedOut = 0
        var sentWatchers: [CompletionSlot<SocketMessage>] = []
        var answersPings = true
        var pingCount = 0
        var pings: [CompletionSlot<Void>] = []

        /// Takes every waiting call out, to be failed.
        mutating func takeWaiters() -> Waiters {
            defer {
                handshake = nil
                receivers = []
                sentWatchers = []
                pings = []
            }
            return Waiters(handshake: handshake, receivers: receivers, sentWatchers: sentWatchers, pings: pings)
        }
    }

    /// Calls waiting on the socket.
    private struct Waiters {
        var handshake: CompletionSlot<Void>?
        var receivers: [CompletionSlot<SocketMessage>] = []
        var sentWatchers: [CompletionSlot<SocketMessage>] = []
        var pings: [CompletionSlot<Void>] = []

        func fail(with error: RealtimeError) {
            handshake?.resolve(.failure(error))
            receivers.forEach { $0.resolve(.failure(error)) }
            sentWatchers.forEach { $0.resolve(.failure(error)) }
            pings.forEach { $0.resolve(.failure(error)) }
        }
    }

    private let state = Mutex(State())

    init(request: URLRequest) {
        self.request = request
    }

    // MARK: - Playing the server

    /// Completes the opening handshake: the connection gets the socket. Does nothing once the socket is open, failed
    /// or closed.
    public func accept() {
        let handshake: CompletionSlot<Void>? = state.withLock { state in
            guard !state.isAccepted, state.failure == nil, !state.isClosed else {
                return nil
            }
            state.isAccepted = true
            defer { state.handshake = nil }
            return state.handshake
        }
        handshake?.resolve(.success(()))
    }

    /// Delivers a message from the server: the connection's next receive gets it. A failed or closed socket ignores
    /// it.
    public func deliver(_ message: SocketMessage) {
        state.withLock { state in
            guard state.failure == nil, !state.isClosed else {
                return
            }
            while !state.receivers.isEmpty {
                if state.receivers.removeFirst().resolve(.success(message)) {
                    return
                }
            }
            state.inbox.append(message)
        }
    }

    /// Fails the socket with `error`, as a server or a network does.
    ///
    /// During the opening handshake, the connection's attempt fails with `error`, such as
    /// ``RealtimeError/handshakeRejected(statusCode:retryAfter:)``. Once open, every pending and later call throws it
    /// once the messages delivered before have been received: ``RealtimeError/closedByServer(code:reason:)`` plays a
    /// server closing the socket, and ``RealtimeError/connectionFailed(_:)`` a dropped connection.
    public func fail(with error: RealtimeError) {
        let waiters: Waiters? = state.withLock { state in
            guard state.failure == nil, !state.isClosed else {
                return nil
            }
            state.failure = error
            return state.takeWaiters()
        }
        waiters?.fail(with: error)
    }

    /// Sets whether the socket answers pings. While it doesn't, pings wait; answering again answers them.
    public func setAnswersPings(_ answers: Bool) {
        let waiting: [CompletionSlot<Void>] = state.withLock { state in
            state.answersPings = answers
            guard answers else {
                return []
            }
            defer { state.pings = [] }
            return state.pings
        }
        for ping in waiting {
            ping.resolve(.success(()))
        }
    }

    /// Whether the socket answers pings.
    public var answersPings: Bool {
        state.withLock { $0.answersPings }
    }

    /// The messages the connection sent on the socket, oldest first.
    public var sentMessages: [SocketMessage] {
        state.withLock { $0.sent }
    }

    /// The next message the connection sends on the socket, waiting until it does.
    ///
    /// Each message is returned once, in the order they were sent, whether or not ``sentMessages`` was read.
    ///
    /// - Throws: How the socket failed, ``RealtimeError/cancelled`` once it's closed, or when the task is cancelled
    ///   first.
    public func nextSentMessage() async throws(RealtimeError) -> SocketMessage {
        let watcher = CompletionSlot<SocketMessage>()
        let ready: Result<SocketMessage, RealtimeError>? = state.withLock { state in
            if state.sentHandedOut < state.sent.count {
                defer { state.sentHandedOut += 1 }
                return .success(state.sent[state.sentHandedOut])
            }
            if state.isClosed {
                return .failure(.cancelled)
            }
            if let failure = state.failure {
                return .failure(failure)
            }
            state.sentWatchers.append(watcher)
            return nil
        }
        if let ready {
            return try ready.get()
        }
        return try await watcher.value()
    }

    /// How many pings the connection has sent on the socket.
    public var pingCount: Int {
        state.withLock { $0.pingCount }
    }

    /// Whether the connection closed the socket, or gave up opening it.
    public var isClosed: Bool {
        state.withLock { $0.isClosed }
    }

    /// Whether the socket is open: accepted, and neither failed nor closed.
    public var isOpen: Bool {
        state.withLock { $0.isAccepted && $0.failure == nil && !$0.isClosed }
    }

    // MARK: - WebSocket

    /// Records the message as sent.
    ///
    /// - Throws: How the socket failed, or ``RealtimeError/cancelled`` once it's closed.
    public func send(_ message: SocketMessage) async throws(RealtimeError) {
        let outcome: Result<Void, RealtimeError> = state.withLock { state in
            if state.isClosed {
                return .failure(.cancelled)
            }
            if let failure = state.failure {
                return .failure(failure)
            }
            state.sent.append(message)
            while state.sentHandedOut < state.sent.count, !state.sentWatchers.isEmpty {
                if state.sentWatchers.removeFirst().resolve(.success(state.sent[state.sentHandedOut])) {
                    state.sentHandedOut += 1
                }
            }
            return .success(())
        }
        try outcome.get()
    }

    /// The next message the test delivers, waiting until it does.
    ///
    /// - Throws: How the socket failed, once the messages delivered before have been received;
    ///   ``RealtimeError/cancelled`` once it's closed, or when the task is cancelled first.
    public func receive() async throws(RealtimeError) -> SocketMessage {
        let receiver = CompletionSlot<SocketMessage>()
        let ready: Result<SocketMessage, RealtimeError>? = state.withLock { state in
            if state.isClosed {
                return .failure(.cancelled)
            }
            if !state.inbox.isEmpty {
                return .success(state.inbox.removeFirst())
            }
            if let failure = state.failure {
                return .failure(failure)
            }
            state.receivers.append(receiver)
            return nil
        }
        if let ready {
            return try ready.get()
        }
        return try await receiver.value()
    }

    /// Counts the ping, and answers it at once, or once the socket answers pings again.
    ///
    /// - Throws: How the socket failed, or ``RealtimeError/cancelled`` once it's closed, or when the task is cancelled
    ///   first.
    public func ping() async throws(RealtimeError) {
        let ping = CompletionSlot<Void>()
        let ready: Result<Void, RealtimeError>? = state.withLock { state in
            if state.isClosed {
                return .failure(.cancelled)
            }
            if let failure = state.failure {
                return .failure(failure)
            }
            state.pingCount += 1
            if state.answersPings {
                return .success(())
            }
            state.pings.append(ping)
            return nil
        }
        if let ready {
            return try ready.get()
        }
        try await ping.value()
    }

    /// Closes the socket: every pending and later call throws ``RealtimeError/cancelled``.
    public func close() {
        let waiters: Waiters? = state.withLock { state in
            guard !state.isClosed else {
                return nil
            }
            state.isClosed = true
            return state.takeWaiters()
        }
        waiters?.fail(with: .cancelled)
    }

    /// Waits until the test accepts the socket or fails it; a cancelled wait closes the socket.
    func waitForHandshake() async throws(RealtimeError) {
        let handshake = CompletionSlot<Void>()
        let ready: Result<Void, RealtimeError>? = state.withLock { state in
            if state.isClosed {
                return .failure(.cancelled)
            }
            if let failure = state.failure {
                return .failure(failure)
            }
            if state.isAccepted {
                return .success(())
            }
            state.handshake = handshake
            return nil
        }
        if let ready {
            return try ready.get()
        }
        do {
            try await handshake.value()
        } catch {
            if error == .cancelled {
                close()
            }
            throw error
        }
    }
}
