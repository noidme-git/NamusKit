import Foundation
import NamusKitAPI
import NamusKitCore

/// A WebSocket connection that stays up: it reconnects with backoff, checks its socket with pings, authenticates every
/// new socket, and moves to a new network without losing a message it hasn't written.
///
/// A connection runs over a series of sockets. It opens one, runs the ``SocketAuthenticator`` on it, and sends and
/// receives on it until it fails. Then it waits, as its ``Configuration/retryPolicy`` says, and opens another; while
/// the device has no network, it waits for one instead. When the device moves to another network, such as from Wi-Fi
/// to cellular, it opens and authenticates a socket on the new network first, moves its traffic over, and only then
/// closes the old one. When its connector's network route changes, as when a private switch is turned on, it closes
/// every socket on the old route at once, and only then opens one on the new route, so nothing more goes out the old
/// way; messages not yet written wait for the new socket.
///
/// ```swift
/// let connection = WebSocketConnection(request: URLRequest(url: URL(string: "wss://live.example.com/socket")!))
/// await connection.start()
///
/// Task {
///     for await message in connection.messages() {
///         handle(message)
///     }
/// }
///
/// try await connection.send(.text("hello"))
/// ```
///
/// Messages wait in a bounded queue, and go out in order, one at a time, while a socket is open. A message whose write
/// fails is written again on the next socket, up to ``Configuration/maximumWriteAttempts`` times, so it can reach the
/// server twice if the failure came after the server got it.
///
/// What the connection promises is that a message not yet written is never dropped. A written message has only been
/// handed to the system: one written just before the network goes down can be lost even though its
/// ``send(_:)`` returned. When every message must arrive, have the server acknowledge them, and send again what isn't
/// acknowledged, as an outbox with acknowledgements does.
///
/// Every wait goes through the clock it's given, so tests drive a connection with a ``ScriptedServer``, a
/// ``ScriptedNetworkMonitor`` and a clock of their own, without a network or a real wait.
///
/// A connection runs until it's stopped, gives up, or is deallocated: dropping the last reference closes its sockets.
public actor WebSocketConnection {
    /// The messages the server sends, across all the connection's sockets, in the order each socket received them.
    ///
    /// The connection keeps what it receives until a reader takes it, so messages that come before anybody reads,
    /// or between one reader and the next, aren't lost. Each message goes to one reader, the one that has waited
    /// longest, so read from one task at a time. A reader that stops, because its task was cancelled or it left the
    /// loop, ends only its own sequence: call this again to read on from the first message it didn't take. Every
    /// sequence ends when the connection is deallocated.
    ///
    /// At most ``Configuration/receiveQueueCapacity`` messages wait unread: while that many do, the connection stops
    /// reading from its socket, so keep up. During a network handover, messages from the old and the new socket can
    /// interleave.
    public nonisolated func messages() -> AsyncStream<SocketMessage> {
        // An unfolding stream takes each message in the reader's own task, only when the reader asks for it, so a
        // cancelled reader leaves the next message in the inbox.
        AsyncStream(unfolding: { [inbox] in
            await inbox.next()
        })
    }

    /// The connection's state now.
    public nonisolated var state: State {
        broadcast.state
    }

    /// The connection's state now, and then each change, in order, until the task iterating the stream stops.
    ///
    /// Each call makes a new stream, so several readers can follow the state at once. A reader that falls far behind
    /// misses older states, never the newest.
    public nonisolated func stateUpdates() -> AsyncStream<State> {
        broadcast.makeStream()
    }

    nonisolated let configuration: Configuration
    nonisolated let opening: SocketOpening
    nonisolated let networkMonitor: (any NetworkMonitor)?
    nonisolated let stopwatch: Stopwatch
    nonisolated let log: Log
    nonisolated let broadcast: StateBroadcast<State>
    nonisolated let inbox: Inbox

    // The connection's state, changed only on the actor and only by its own methods.

    /// The last ID given to an attempt, a socket, a message or a timer; IDs are never reused.
    var lastID: UInt64 = 0
    /// How many attempts in a row have failed, counting a socket that dropped before it held as a failed attempt.
    var failures = 0
    /// The attempt to open a socket while the connection is connecting.
    var attempt: Attempt?
    /// A second socket opening on a new network while the connection is open.
    var handover: Attempt?
    /// How many handovers in a row have failed since the network last changed.
    var handoverFailures = 0
    /// The wait before the next try at a handover that failed.
    var handoverRetry: Scheduled?
    /// The wait before the next attempt.
    var retry: Scheduled?
    /// A wait the server asked for, which a new network doesn't cut short.
    var serverWait: ServerWait?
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
    /// Follows the connector's network route while the connection runs.
    var watchingRoute: Task<Void, Never>?
    var network: NetworkChangeTracker
    /// When the network last changed for good, on the connection's stopwatch.
    var lastNetworkChange: Duration?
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
    ///     failures, handovers and queued messages, never URLs, headers or messages' content. Each socket's opening
    ///     is logged under "realtime.opening", and its pings under "realtime.heartbeat". Silent by default. The
    ///     default connector and network monitor are made without it, so they log nothing: to log what they do too,
    ///     pass a ``URLSessionWebSocketConnector`` and a ``SystemNetworkMonitor`` made with this log, as
    ///     <doc:GettingStarted> shows.
    public init(
        request: URLRequest,
        connector: some WebSocketConnector = URLSessionWebSocketConnector(),
        authenticator: (any SocketAuthenticator)? = nil,
        networkMonitor: (any NetworkMonitor)? = SystemNetworkMonitor(),
        configuration: Configuration = Configuration(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        let stopwatch = Stopwatch(clock)
        self.stopwatch = stopwatch
        self.configuration = configuration
        self.networkMonitor = networkMonitor
        opening = SocketOpening(
            request: request,
            connector: connector,
            authenticator: authenticator,
            authenticationTimeout: configuration.authenticationTimeout,
            stopwatch: stopwatch,
            log: log
        )
        inbox = Inbox(capacity: configuration.receiveQueueCapacity, log: log)
        var log = log
        log.category = "realtime"
        self.log = log
        broadcast = StateBroadcast(.closed(.stopped))
        outbox = Outbox(capacity: configuration.sendQueueCapacity, overflowPolicy: configuration.overflowPolicy)
        network = NetworkChangeTracker(settleTime: configuration.networkSettleTime)
    }

    deinit {
        attempt?.task.cancel()
        handover?.task.cancel()
        handoverRetry?.task.cancel()
        retry?.task.cancel()
        settling?.task.cancel()
        watching?.cancel()
        watchingRoute?.cancel()
        active?.shutDown()
        for link in draining.values {
            link.shutDown()
        }
        inbox.finish()
        broadcast.finish()
    }

    /// Starts connecting, and returns at once; follow ``stateUpdates()`` to see the connection open.
    ///
    /// While the connection waits to retry, or waits for a network, it tries again at once, as for a "Retry now"
    /// button, even within a wait the server asked for. While it's connecting or open, this does nothing.
    public func start() {
        switch state {
        case .closed:
            failures = 0
            network = NetworkChangeTracker(settleTime: configuration.networkSettleTime)
            startWatchingNetwork()
            startWatchingNetworkRoute()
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

    /// Sends a message, and returns once it's written to an open socket: handed to the system to send, which doesn't
    /// mean the server has it yet.
    ///
    /// The message waits in the send queue, behind those sent before it, and goes out once a socket is open and
    /// authenticated and the messages ahead of it are written. When the queue is full, the
    /// ``Configuration/overflowPolicy`` decides what's dropped. A message whose write fails is written again on the
    /// next socket, up to ``Configuration/maximumWriteAttempts`` times.
    ///
    /// - Parameter message: The message to send.
    /// - Throws: ``RealtimeError/queueFull`` when the message was refused or dropped to make room, the socket's error
    ///   when its last allowed write failed,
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
