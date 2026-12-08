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

    private nonisolated let request: URLRequest
    private nonisolated let connector: any WebSocketConnector
    private nonisolated let authenticator: (any Authenticator)?
    private nonisolated let networkMonitor: (any NetworkMonitor)?
    private nonisolated let configuration: Configuration
    private nonisolated let timeline: Timeline
    private nonisolated let log: Log?
    private nonisolated let broadcast: StateBroadcast
    private nonisolated let inbox: AsyncStream<SocketMessage>.Continuation

    /// The last ID given to an attempt, a socket, a message or a timer; IDs are never reused.
    private var lastID: UInt64 = 0
    /// How many attempts in a row have failed since a socket last opened.
    private var failures = 0
    /// The attempt to open a socket while the connection is connecting.
    private var attempt: Attempt?
    /// A second socket opening on a new network while the connection is open.
    private var handover: Attempt?
    /// The wait before the next attempt.
    private var retry: Scheduled?
    /// The socket carrying the connection's traffic while it's open.
    private var active: Link?
    /// Sockets handed over from, still delivering what the server sent them.
    private var draining: [UInt64: Link] = [:]
    /// Messages waiting to be written, oldest first.
    private var outbox: [Outgoing] = []
    /// The message being written now.
    private var write: Write?
    /// Follows the network path while the connection runs.
    private var watching: Task<Void, Never>?
    private var network: NetworkChangeTracker
    /// The wait for a new network to hold for the settle time.
    private var settling: Scheduled?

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
    ///   - logSink: Where the connection logs what happens to it: states, attempts, failures and handovers, never
    ///     URLs, headers or messages.
    public init(
        request: URLRequest,
        connector: some WebSocketConnector = URLSessionWebSocketConnector(),
        authenticator: (any Authenticator)? = nil,
        networkMonitor: (any NetworkMonitor)? = SystemNetworkMonitor(),
        configuration: Configuration = Configuration(),
        clock: some Clock<Duration> = ContinuousClock(),
        logSink: (any LogSink)? = nil
    ) {
        self.request = request
        self.connector = connector
        self.authenticator = authenticator
        self.networkMonitor = networkMonitor
        self.configuration = configuration
        timeline = Timeline(clock)
        log = logSink.map { Log(category: "realtime", sink: $0, minimumLevel: .debug) }
        broadcast = StateBroadcast(.closed(.stopped))
        network = NetworkChangeTracker(settleTime: configuration.networkSettleTime)
        (messages, inbox) = AsyncStream.makeStream(of: SocketMessage.self)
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

    // MARK: - Starting and stopping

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

    // MARK: - Sending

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

    /// Puts a message in the queue, or turns it away: closed, cancelled, or refused by the overflow policy.
    private func enqueue(_ item: Outgoing) {
        if case .closed(let reason) = state {
            item.finish(.failure(reason))
            return
        }
        if Task.isCancelled {
            item.finish(.failure(.cancelled))
            return
        }
        let capacity = max(1, configuration.queueCapacity)
        if state != .open, outbox.count >= capacity {
            switch configuration.overflowPolicy {
            case .refuseNew:
                note(.notice, "Refused a message: \(outbox.count) already wait")
                item.finish(.failure(.queueFull))
                return
            case .dropOldest:
                while outbox.count >= capacity {
                    outbox.removeFirst().finish(.failure(.queueFull))
                }
                note(.notice, "Dropped the oldest waiting message to make room")
            }
        }
        outbox.append(item)
        pumpWrites()
    }

    /// Takes a cancelled message out of the queue, or marks it cancelled while it's being written, so a failed write
    /// doesn't put it back.
    private func withdraw(_ id: UInt64) {
        if let index = outbox.firstIndex(where: { $0.id == id }) {
            outbox.remove(at: index).finish(.failure(.cancelled))
        } else if write?.item.id == id {
            write?.isCancelled = true
        }
    }

    /// Writes the oldest waiting message to the open socket, unless a write is already going: one at a time, so they
    /// go in order.
    private func pumpWrites() {
        guard write == nil, let link = active, !outbox.isEmpty else {
            return
        }
        let item = outbox.removeFirst()
        write = Write(item: item, linkID: link.id)
        let socket = link.socket
        Task { [weak self] in
            let result: Result<Void, RealtimeError>
            do throws(RealtimeError) {
                try await socket.send(item.message)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            guard let self else {
                item.finish(.failure(.stopped))
                return
            }
            await self.writeFinished(result)
        }
    }

    /// Settles the message just written: done, or back at the front of the queue when its socket failed.
    private func writeFinished(_ result: Result<Void, RealtimeError>) {
        guard let write else {
            return
        }
        self.write = nil
        switch result {
        case .success:
            write.item.finish(.success(()))
        case .failure(let error):
            if write.isCancelled {
                write.item.finish(.failure(.cancelled))
            } else if case .closed(let reason) = state {
                write.item.finish(.failure(reason))
            } else {
                outbox.insert(write.item, at: 0)
            }
            linkFailed(write.linkID, error)
        }
        pumpWrites()
    }

    // MARK: - Attempts

    /// Starts an attempt to open a socket, in place of any attempt or wait before it.
    private func beginAttempt() {
        retry?.task.cancel()
        retry = nil
        attempt?.task.cancel()
        attempt = makeAttempt()
        transition(to: .connecting)
    }

    /// Opens a socket and authenticates it, then reports back with the attempt's ID.
    private func makeAttempt() -> Attempt {
        lastID += 1
        let id = lastID
        let openTimeout = configuration.openTimeout * (1 << min(failures, 2))
        let authenticationTimeout = configuration.authenticationTimeout
        let task = Task { [weak self, request, connector, authenticator, timeline] in
            let outcome = await Self.openSocket(
                request,
                connector: connector,
                authenticator: authenticator,
                openTimeout: openTimeout,
                authenticationTimeout: authenticationTimeout,
                timeline: timeline
            )
            guard let self else {
                if case .success(let opened) = outcome {
                    opened.socket.close()
                }
                return
            }
            await self.attemptFinished(id, outcome)
        }
        return Attempt(id: id, startedAt: timeline.now, task: task)
    }

    /// Opens a socket within `openTimeout`, and runs the authenticator on it within `authenticationTimeout`.
    private static func openSocket(
        _ request: URLRequest,
        connector: any WebSocketConnector,
        authenticator: (any Authenticator)?,
        openTimeout: Duration,
        authenticationTimeout: Duration,
        timeline: Timeline
    ) async -> Result<OpenedSocket, RealtimeError> {
        let socket: any WebSocket
        do throws(RealtimeError) {
            socket = try await withDeadline(openTimeout, on: timeline, discard: { $0.close() }) {
                () async throws(RealtimeError) -> any WebSocket in
                try await connector.connect(request)
            }
        } catch {
            return .failure(error)
        }
        guard let authenticator else {
            return .success(OpenedSocket(socket: socket, forwarded: []))
        }
        let pending = PendingSocket(socket: socket, request: request)
        do throws(RealtimeError) {
            try await withDeadline(authenticationTimeout, on: timeline, onTimeout: { socket.close() }) {
                () async throws(RealtimeError) in
                try await pending.authenticate(with: authenticator)
            }
        } catch {
            socket.close()
            return .failure(error)
        }
        return .success(OpenedSocket(socket: socket, forwarded: pending.finish()))
    }

    /// Takes the outcome of an attempt or a handover; one given up on meanwhile only has its socket closed.
    private func attemptFinished(_ id: UInt64, _ outcome: Result<OpenedSocket, RealtimeError>) {
        if let attempt, attempt.id == id {
            self.attempt = nil
            switch outcome {
            case .success(let opened):
                note(.info, "Open after \(failures + 1) attempt(s)")
                failures = 0
                activate(opened, startedAt: attempt.startedAt)
                transition(to: .open)
                pumpWrites()
            case .failure(let error):
                failures += 1
                note(.notice, "Attempt \(failures) failed: \(error)")
                scheduleRetry(after: error)
            }
        } else if let handover, handover.id == id {
            self.handover = nil
            switch outcome {
            case .success(let opened):
                completeHandover(to: opened, startedAt: handover.startedAt)
            case .failure(let error):
                note(.notice, "The socket on the new network failed (\(error)); the old one carries on")
            }
        } else if case .success(let opened) = outcome {
            opened.socket.close()
        }
    }

    /// Waits before the next attempt, or for a network, or closes the connection when the failure is final or the
    /// policy's attempts have run out.
    private func scheduleRetry(after error: RealtimeError) {
        guard let delay = retryDelay(after: error) else {
            note(.warning, "Closed after \(failures) failed attempt(s): \(error)")
            shutDown(error)
            return
        }
        guard network.isAvailable else {
            note(.info, "No network: waiting for one")
            transition(to: .waitingForNetwork)
            return
        }
        lastID += 1
        let id = lastID
        let task = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(for: delay)
            } catch {
                return
            }
            await self?.retryDue(id)
        }
        retry = Scheduled(id: id, task: task)
        note(.info, "Retrying in \(delay)")
        transition(to: .waitingToRetry(at: Date.now.addingTimeInterval(delay / .seconds(1)), after: error))
    }

    private func retryDue(_ id: UInt64) {
        guard retry?.id == id else {
            return
        }
        retry = nil
        beginAttempt()
    }

    /// The wait before the next attempt, or `nil` when there's to be none.
    private func retryDelay(after error: RealtimeError) -> Duration? {
        let policy = configuration.retryPolicy
        guard isWorthRetrying(error), failures < max(1, policy.maximumAttempts) else {
            return nil
        }
        let backoff = policy.reconnectDelay(afterFailures: failures, randomUnit: Double.random(in: 0..<1))
        guard case .handshakeRejected(_, let asked?) = error else {
            return backoff
        }
        guard asked <= policy.maximumRetryAfter else {
            return nil
        }
        return max(asked, backoff)
    }

    /// Whether another attempt might get past `error`.
    private func isWorthRetrying(_ error: RealtimeError) -> Bool {
        switch error {
        case .handshakeRejected(let statusCode, _):
            configuration.retryPolicy.retryableStatusCodes.contains(statusCode)
        case .closedByServer(let code, _):
            !configuration.finalCloseCodes.contains(code)
        case .connectionFailed(let code):
            !Self.lastingConnectionFailures.contains(code)
        case .invalidURL, .authenticationRejected, .stopped:
            false
        case .routeUnavailable, .messageTooLarge, .timedOut, .authenticationFailed, .queueFull, .cancelled:
            true
        }
    }

    /// Connection failures that another attempt would meet again.
    private static let lastingConnectionFailures: Set<URLError.Code> = [
        .badURL, .unsupportedURL, .appTransportSecurityRequiresSecureConnection,
    ]

    // MARK: - Open sockets

    /// Makes `opened` the socket that carries the traffic: what it forwarded first, then what it receives.
    private func activate(_ opened: OpenedSocket, startedAt: Duration) {
        for message in opened.forwarded {
            inbox.yield(message)
        }
        lastID += 1
        let id = lastID
        let socket = opened.socket
        let receiving = Task { [weak self, inbox] in
            while true {
                do throws(RealtimeError) {
                    let message = try await socket.receive()
                    inbox.yield(message)
                } catch {
                    await self?.linkFailed(id, error)
                    return
                }
            }
        }
        active = Link(
            id: id,
            socket: socket,
            startedAt: startedAt,
            receiving: receiving,
            heartbeat: makeHeartbeat(linkID: id, socket: socket)
        )
    }

    /// Pings `socket` every heartbeat interval, and reports it failed after too many pings in a row go unanswered.
    private func makeHeartbeat(linkID: UInt64, socket: any WebSocket) -> Task<Void, Never>? {
        guard let interval = configuration.heartbeatInterval, interval > .zero else {
            return nil
        }
        let limit = max(1, configuration.missedHeartbeatLimit)
        return Task { [weak self, timeline] in
            var missed = 0
            var pingAt = timeline.now + interval
            while true {
                do {
                    try await timeline.sleep(until: pingAt)
                } catch {
                    return
                }
                let sentAt = timeline.now
                do throws(RealtimeError) {
                    try await withDeadline(interval, on: timeline) { () async throws(RealtimeError) in
                        try await socket.ping()
                    }
                    missed = 0
                } catch .timedOut {
                    missed += 1
                    if missed >= limit {
                        await self?.linkFailed(linkID, .timedOut)
                        return
                    }
                } catch {
                    if !Task.isCancelled {
                        await self?.linkFailed(linkID, error)
                    }
                    return
                }
                pingAt = sentAt + interval
            }
        }
    }

    /// Takes a socket that failed: a draining one is just closed; the open one is closed, and the connection
    /// reconnects, carried on by a handover already opening when there is one.
    private func linkFailed(_ id: UInt64, _ error: RealtimeError) {
        if let link = draining.removeValue(forKey: id) {
            link.shutDown()
            return
        }
        guard let link = active, link.id == id else {
            return
        }
        active = nil
        link.shutDown()
        note(.notice, "The socket failed: \(error)")
        if let handover {
            self.handover = nil
            attempt = handover
            transition(to: .connecting)
            return
        }
        failures = 1
        scheduleRetry(after: error)
    }

    // MARK: - Networks

    private func startWatchingNetwork() {
        guard watching == nil, let networkMonitor else {
            return
        }
        watching = Task { [weak self, networkMonitor] in
            for await path in networkMonitor.pathUpdates() {
                guard let self else {
                    return
                }
                await self.pathChanged(path)
            }
        }
    }

    /// Takes a new path: a lost network pauses the retries, a network back resumes them, and a change that holds
    /// moves the connection over.
    private func pathChanged(_ path: NetworkPath) {
        let change = network.observe(path, at: timeline.now)
        scheduleSettling()
        switch state {
        case .waitingToRetry where !path.isAvailable:
            retry?.task.cancel()
            retry = nil
            note(.info, "No network: waiting for one")
            transition(to: .waitingForNetwork)
        case .waitingForNetwork where path.isAvailable:
            note(.info, "A network came: trying again now")
            failures = 0
            beginAttempt()
        default:
            break
        }
        if let change {
            networkChanged(since: change)
        }
    }

    /// Waits for a pending network change to hold for the settle time.
    private func scheduleSettling() {
        settling?.task.cancel()
        settling = nil
        guard let deadline = network.settleDeadline else {
            return
        }
        lastID += 1
        let id = lastID
        let task = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(until: deadline)
            } catch {
                return
            }
            await self?.settleDue(id)
        }
        settling = Scheduled(id: id, task: task)
    }

    private func settleDue(_ id: UInt64) {
        guard settling?.id == id else {
            return
        }
        settling = nil
        if let change = network.settle(at: timeline.now) {
            networkChanged(since: change)
        } else {
            scheduleSettling()
        }
    }

    /// Moves the connection to the network the device has used since `since`. A socket or an attempt that started
    /// before then went out on the old network: an open socket is handed over, an attempt is started again, and a
    /// wait ends at once. One that started since is already on the new network, and carries on.
    private func networkChanged(since: Duration) {
        switch state {
        case .open:
            guard let active, active.startedAt < since else {
                return
            }
            if let handover {
                guard handover.startedAt < since else {
                    return
                }
                handover.task.cancel()
            }
            note(.info, "The network changed: opening a socket on the new one before closing the old one")
            handover = makeAttempt()
        case .connecting:
            guard let attempt, attempt.startedAt < since else {
                return
            }
            note(.info, "The network changed: starting the attempt again on the new one")
            failures = 0
            beginAttempt()
        case .waitingToRetry, .waitingForNetwork:
            note(.info, "The network changed: trying again now")
            failures = 0
            beginAttempt()
        case .closed:
            break
        }
    }

    /// Moves the traffic to the socket opened on the new network, and lets the old one drain.
    private func completeHandover(to opened: OpenedSocket, startedAt: Duration) {
        let previous = active
        activate(opened, startedAt: startedAt)
        if let previous {
            drain(previous)
        } else {
            transition(to: .open)
        }
        note(.info, "Moved to the socket on the new network")
        pumpWrites()
    }

    /// Lets an old socket deliver what the server sent it for the drain time, without pinging it, then closes it.
    private func drain(_ link: Link) {
        var link = link
        link.heartbeat?.cancel()
        link.heartbeat = nil
        let id = link.id
        let drainTime = configuration.handoverDrainTime
        link.drainTimer = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(for: drainTime)
            } catch {
                return
            }
            await self?.drainEnded(id)
        }
        draining[id] = link
    }

    private func drainEnded(_ id: UInt64) {
        draining.removeValue(forKey: id)?.shutDown()
    }

    // MARK: - State

    /// Ends everything the connection runs, fails the waiting messages with `reason`, and closes with it.
    private func shutDown(_ reason: RealtimeError) {
        attempt?.task.cancel()
        attempt = nil
        handover?.task.cancel()
        handover = nil
        retry?.task.cancel()
        retry = nil
        settling?.task.cancel()
        settling = nil
        watching?.cancel()
        watching = nil
        active?.shutDown()
        active = nil
        for link in draining.values {
            link.shutDown()
        }
        draining = [:]
        failures = 0
        transition(to: .closed(reason))
        let waiting = outbox
        outbox = []
        for item in waiting {
            item.finish(.failure(reason))
        }
    }

    private func transition(to newState: State) {
        if newState != state {
            note(.debug, "Now \(public: newState)")
        }
        broadcast.publish(newState)
    }

    private func note(_ level: LogLevel, _ message: @autoclosure () -> LogMessage) {
        log?.log(level: level, message())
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

// MARK: - Parts

extension WebSocketConnection {
    /// An attempt to open and authenticate a socket.
    private struct Attempt {
        let id: UInt64
        /// When the attempt started, on the connection's timeline: the network it went out on was the one in use then.
        let startedAt: Duration
        let task: Task<Void, Never>
    }

    /// A socket that opened and authenticated, with the messages the authenticator forwarded.
    private struct OpenedSocket: Sendable {
        let socket: any WebSocket
        let forwarded: [SocketMessage]
    }

    /// An open socket, with the tasks that read it and check it.
    private struct Link {
        let id: UInt64
        let socket: any WebSocket
        /// When the attempt that opened the socket started.
        let startedAt: Duration
        let receiving: Task<Void, Never>
        var heartbeat: Task<Void, Never>?
        var drainTimer: Task<Void, Never>?

        /// Stops the tasks and closes the socket.
        func shutDown() {
            heartbeat?.cancel()
            drainTimer?.cancel()
            receiving.cancel()
            socket.close()
        }
    }

    /// A message waiting to be written, and the caller waiting for it.
    private struct Outgoing: Sendable {
        let id: UInt64
        let message: SocketMessage
        let continuation: CheckedContinuation<Result<Void, RealtimeError>, Never>

        /// Tells the caller how the message fared. Called once for each message.
        func finish(_ result: Result<Void, RealtimeError>) {
            continuation.resume(returning: result)
        }
    }

    /// The message being written, and the socket it's written to.
    private struct Write {
        let item: Outgoing
        let linkID: UInt64
        /// Whether the caller's task was cancelled during the write, so a failed write isn't queued again.
        var isCancelled = false
    }

    /// A wait that ends in a call back to the connection, identified so that a wait replaced meanwhile is ignored.
    private struct Scheduled {
        let id: UInt64
        let task: Task<Void, Never>
    }
}
