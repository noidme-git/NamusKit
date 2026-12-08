import Foundation
import NamusKitAPI
import NamusKitCore

/// A WebSocket connection that stays up: it reconnects with backoff, checks its socket with pings, authenticates every
/// new socket, and moves to a new network without dropping a message.
///
/// A connection runs over a series of sockets. It opens one, runs the ``Authenticator`` on it, and sends and receives
/// on it until it fails. Then it waits, as its ``Configuration/retryPolicy`` says, and opens another; while the device
/// has no network, it waits for one instead. When the device moves to another network, such as from Wi-Fi to
/// cellular, it opens and authenticates a socket on the new network first, moves its traffic over, and only then
/// closes the old one.
///
/// ```swift
/// let connection = WebSocketConnection(request: URLRequest(url: URL(string: "wss://live.example.com/socket")!))
/// await connection.start()
///
/// Task {
///     for await message in connection.messages {
///         handle(message)
///     }
/// }
///
/// try await connection.send(.text("hello"))
/// ```
///
/// Messages sent while the connection isn't open wait in a bounded queue, and go out in order once it is. A message
/// whose write fails is sent again on the next socket, so it's never dropped, but it can reach the server twice if the
/// failure came after the server got it.
///
/// Every wait goes through the clock it's given, so tests drive a connection with a ``ScriptedServer``, a
/// ``ScriptedNetworkMonitor`` and a clock of their own, without a network or a real wait.
///
/// A connection runs until it's stopped, gives up, or is deallocated: dropping the last reference closes its sockets.
public actor WebSocketConnection {
    /// Every message the server sends, across all the connection's sockets, in the order each socket received them.
    ///
    /// The stream starts with the connection, so messages that come before anybody reads are kept, and it ends when
    /// the connection is deallocated. Read it from one task, and keep up: each message goes to one reader, and the
    /// stream holds what hasn't been read. During a network handover, messages from the old and the new socket can
    /// interleave.
    public nonisolated let messages: AsyncStream<SocketMessage>

    /// The connection's state now.
    public nonisolated var state: State {
        broadcast.state
    }

    /// The connection's state now, and then each change, in order, until the task iterating the stream stops.
    ///
    /// Each access makes a new stream, so several readers can follow the state at once. A reader that falls far
    /// behind misses older states, never the newest.
    public nonisolated var stateUpdates: AsyncStream<State> {
        broadcast.makeStream()
    }

    nonisolated let configuration: Configuration
    nonisolated let opening: SocketOpening
    nonisolated let networkMonitor: (any NetworkMonitor)?
    nonisolated let timeline: Timeline
    nonisolated let log: Log
    nonisolated let broadcast: StateBroadcast
    nonisolated let inbox: AsyncStream<SocketMessage>.Continuation

    // The connection's state, changed only on the actor and only by its own methods.

    /// The last ID given to an attempt, a socket, a message or a timer; IDs are never reused.
    var lastID: UInt64 = 0
    /// How many attempts in a row have failed since a socket last opened.
    var failures = 0
    /// The attempt to open a socket while the connection is connecting.
    var attempt: Attempt?
    /// A second socket opening on a new network while the connection is open.
    var handover: Attempt?
    /// The wait before the next attempt.
    var retry: Scheduled?
    /// The socket carrying the connection's traffic while it's open.
    var active: Link?
    /// Sockets handed over from, still delivering what the server sent them.
    var draining: [UInt64: Link] = [:]
    /// Messages waiting to be written.
    var outbox: Outbox<Outgoing>
    /// The message being written now.
    var write: Write?
    /// Follows the network path while the connection runs.
    var watching: Task<Void, Never>?
    var network: NetworkChangeTracker
    /// The wait for a new network to hold for the settle time.
    var settling: Scheduled?

    /// Creates a connection, closed until ``start()`` is called.
    ///
    /// - Parameters:
    ///   - request: The opening handshake's request, sent for every socket: a `ws` or `wss` URL, and any headers,
    ///     such as `Sec-WebSocket-Protocol`.
    ///   - connector: Opens the sockets; by default a ``URLSessionWebSocketConnector`` on a direct route.
    ///   - authenticator: Authenticates every new socket before it counts as open; `nil` when the server needs no
    ///     authentication.
    ///   - networkMonitor: Tells the connection which network the device is on, so it waits while there's none and
    ///     hands over when it changes; by default a ``SystemNetworkMonitor``. With `nil`, the network is taken as
    ///     always there, and a dead socket is found by its pings.
    ///   - configuration: How the connection retries, checks its socket, queues messages and moves between networks.
    ///   - clock: The clock every wait and timeout goes through.
    ///   - log: Where the connection logs what happens to it, under the category "realtime": states, attempts,
    ///     failures and handovers, never URLs, headers or messages. Silent by default.
    public init(
        request: URLRequest,
        connector: some WebSocketConnector = URLSessionWebSocketConnector(),
        authenticator: (any Authenticator)? = nil,
        networkMonitor: (any NetworkMonitor)? = SystemNetworkMonitor(),
        configuration: Configuration = Configuration(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        let timeline = Timeline(clock)
        self.timeline = timeline
        self.configuration = configuration
        self.networkMonitor = networkMonitor
        opening = SocketOpening(
            request: request,
            connector: connector,
            authenticator: authenticator,
            authenticationTimeout: configuration.authenticationTimeout,
            timeline: timeline
        )
        var log = log
        log.category = "realtime"
        self.log = log
        broadcast = StateBroadcast(.closed(.stopped))
        outbox = Outbox(capacity: configuration.queueCapacity, overflowPolicy: configuration.overflowPolicy)
        network = NetworkChangeTracker(settleTime: configuration.networkSettleTime)
        let (messages, inbox) = AsyncStream.makeStream(of: SocketMessage.self)
        self.messages = messages
        self.inbox = inbox
    }

    deinit {
        attempt?.task.cancel()
        handover?.task.cancel()
        retry?.task.cancel()
        settling?.task.cancel()
        watching?.cancel()
        active?.shutDown()
        for link in draining.values {
            link.shutDown()
        }
        inbox.finish()
        broadcast.finish()
    }

    /// Starts connecting, and returns at once; follow ``stateUpdates`` to see the connection open.
    ///
    /// While the connection waits to retry, or waits for a network, it tries again at once. While it's connecting or
    /// open, this does nothing.
    public func start() {
        switch state {
        case .closed:
            failures = 0
            network = NetworkChangeTracker(settleTime: configuration.networkSettleTime)
            startWatchingNetwork()
            note(.info, "Starting")
            beginAttempt()
        case .waitingToRetry, .waitingForNetwork:
            note(.info, "Trying again now, as asked")
            beginAttempt()
        case .connecting, .open:
            break
        }
    }

    /// Closes the connection and its sockets, and fails every message still waiting with ``RealtimeError/stopped``.
    ///
    /// The state becomes ``State/closed(_:)`` with ``RealtimeError/stopped``. A connection already closed stays as it
    /// is, with the reason it closed. Call ``start()`` to connect again.
    public func stop() {
        if case .closed = state {
            return
        }
        note(.info, "Stopping")
        shutDown(.stopped)
    }

    /// Sends a message, and returns once it's written to an open socket.
    ///
    /// While the connection isn't open, the message waits in its queue, behind those sent before it, and goes out
    /// once a socket is open and authenticated. When the queue is full, the ``Configuration/overflowPolicy`` decides
    /// what's dropped. A message whose write fails is sent again on the next socket.
    ///
    /// - Parameter message: The message to send.
    /// - Throws: ``RealtimeError/queueFull`` when the message was refused or dropped to make room,
    ///   ``RealtimeError/cancelled`` when the task was cancelled while the message waited, and the reason the
    ///   connection is closed when it is, or closes before the message goes out: ``RealtimeError/stopped`` before
    ///   ``start()`` and after ``stop()``.
    public func send(_ message: SocketMessage) async throws(RealtimeError) {
        if case .closed(let reason) = state {
            throw reason
        }
        lastID += 1
        let id = lastID
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Result<Void, RealtimeError>, Never>) in
                enqueue(Outgoing(id: id, message: message, continuation: continuation))
            }
        } onCancel: {
            Task { await self.withdraw(id) }
        }
        try result.get()
    }

    /// How many messages wait to be written, the one being written not included.
    var waitingMessageCount: Int {
        outbox.count
    }

    /// How many old sockets are draining after a handover.
    var drainingSocketCount: Int {
        draining.count
    }
}
