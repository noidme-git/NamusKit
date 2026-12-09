import Foundation
import Synchronization

/// A socket opened on a ``ScriptedServer``: the connection uses it as a ``WebSocket``, and the test plays the server
/// through it.
///
/// It answers pings at once unless told otherwise, delivers the messages the test gives it in order, and records what
/// the connection sends. Its writes finish at once, unless the test holds them to finish or fail each one itself. A
/// socket the test fails, or the connection closes, fails every pending and later call.
public final class ScriptedSocket: WebSocket {
    /// The request the connection opened the socket with.
    public let request: URLRequest

    struct State {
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
        var holdsSends = false
        var heldSends: [HeldSend] = []
        var heldLog: [SocketMessage] = []
        var heldHandedOut = 0
        var heldWatchers: [CompletionSlot<SocketMessage>] = []

        /// Takes every waiting call out, to be failed.
        mutating func takeWaiters() -> Waiters {
            defer {
                handshake = nil
                receivers = []
                sentWatchers = []
                pings = []
                heldSends = []
                heldWatchers = []
            }
            return Waiters(
                handshake: handshake,
                receivers: receivers,
                sentWatchers: sentWatchers + heldWatchers,
                pings: pings,
                heldWrites: heldSends.map(\.write)
            )
        }

        /// Records `message` as sent, and hands it to the tests waiting for the next sent message.
        mutating func recordSent(_ message: SocketMessage) {
            sent.append(message)
            while sentHandedOut < sent.count, !sentWatchers.isEmpty {
                if sentWatchers.removeFirst().resolve(.success(sent[sentHandedOut])) {
                    sentHandedOut += 1
                }
            }
        }
    }

    /// A write the socket holds until the test finishes or fails it.
    struct HeldSend {
        let message: SocketMessage
        let write: CompletionSlot<Void>
    }

    /// Calls waiting on the socket.
    struct Waiters {
        var handshake: CompletionSlot<Void>?
        var receivers: [CompletionSlot<SocketMessage>] = []
        var sentWatchers: [CompletionSlot<SocketMessage>] = []
        var pings: [CompletionSlot<Void>] = []
        var heldWrites: [CompletionSlot<Void>] = []

        func fail(with error: RealtimeError) {
            handshake?.resolve(.failure(error))
            receivers.forEach { $0.resolve(.failure(error)) }
            sentWatchers.forEach { $0.resolve(.failure(error)) }
            pings.forEach { $0.resolve(.failure(error)) }
            heldWrites.forEach { $0.resolve(.failure(error)) }
        }
    }

    let state = Mutex(State())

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

}

extension ScriptedSocket {
    // MARK: - WebSocket

    /// Records the message as sent, at once or, while the socket holds its writes, once the test finishes the write.
    ///
    /// - Throws: How the socket failed, the error the test failed a held write with, or ``RealtimeError/cancelled``
    ///   once it's closed, or when the task is cancelled while the write is held.
    public func send(_ message: SocketMessage) async throws(RealtimeError) {
        let write = CompletionSlot<Void>()
        let outcome: Result<Void, RealtimeError>? = state.withLock { state in
            if state.isClosed {
                return .failure(.cancelled)
            }
            if let failure = state.failure {
                return .failure(failure)
            }
            guard state.holdsSends else {
                state.recordSent(message)
                return .success(())
            }
            state.heldSends.append(HeldSend(message: message, write: write))
            state.heldLog.append(message)
            while state.heldHandedOut < state.heldLog.count, !state.heldWatchers.isEmpty {
                if state.heldWatchers.removeFirst().resolve(.success(state.heldLog[state.heldHandedOut])) {
                    state.heldHandedOut += 1
                }
            }
            return nil
        }
        if let outcome {
            return try outcome.get()
        }
        try await write.value()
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
