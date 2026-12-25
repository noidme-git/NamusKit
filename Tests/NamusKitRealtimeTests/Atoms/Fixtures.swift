import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitCoreTesting
@testable import NamusKitRealtime
import Synchronization
import Testing

/// The request every test connection opens its sockets with.
let socketRequest = URLRequest(url: URL(string: "wss://example.com/socket")!)

extension NetworkPath {
    /// A Wi-Fi network called "home" in tests.
    static let homeWiFi = NetworkPath(interface: .wifi, identifier: "home")
    /// Another Wi-Fi network, called "office" in tests.
    static let officeWiFi = NetworkPath(interface: .wifi, identifier: "office")
    /// A cellular network.
    static let cellular = NetworkPath(interface: .cellular)
}

extension WebSocketConnection.Configuration {
    /// Exact waits, no pings: retries wait 1, 2, 4 and then 8 seconds, forever, without jitter; a socket holds after
    /// 30 seconds open; a new network must hold for 1 second, and an old socket drains for 2.
    static var testing: Self {
        WebSocketConnection.Configuration(
            retryPolicy: RetryPolicy(
                maximumAttempts: .max,
                backoff: Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(8), multiplier: 2, jitter: 0),
                maximumRetryAfter: .seconds(300),
                retryableStatusCodes: WebSocketConnection.Configuration.retryableHandshakeStatusCodes
            ),
            handshakeTimeout: .seconds(15),
            authenticationTimeout: .seconds(10),
            pingInterval: nil,
            missedPingLimit: 2,
            stableConnectionTime: .seconds(30),
            sendQueueCapacity: 100,
            overflowPolicy: .refuseNew,
            maximumWriteAttempts: 3,
            receiveQueueCapacity: 100,
            networkSettleTime: .seconds(1),
            handoverDrainTime: .seconds(2)
        )
    }
}

/// A connection wired to a scripted server, a manual clock and, when given one, a scripted network.
struct Harness {
    let server = ScriptedServer()
    let clock: ManualClock
    let network: ScriptedNetworkMonitor?
    let logs = InMemoryLogSink()
    let connection: WebSocketConnection

    /// - Parameters:
    ///   - clock: The clock the connection waits on; a new one by default.
    ///   - alsoLoggingTo: A sink that gets the connection's entries too, after ``logs``, such as one that moves the
    ///     clock as a line is written.
    init(
        configuration: WebSocketConnection.Configuration = .testing,
        authenticator: (any SocketAuthenticator)? = nil,
        network: ScriptedNetworkMonitor? = nil,
        clock: ManualClock = ManualClock(),
        alsoLoggingTo extraSink: (any LogSink)? = nil
    ) {
        self.network = network
        self.clock = clock
        let sink: any LogSink = if let extraSink { FanOutLogSink([logs, extraSink]) } else { logs }
        connection = WebSocketConnection(
            request: socketRequest,
            connector: server,
            authenticator: authenticator,
            networkMonitor: network,
            configuration: configuration,
            clock: clock,
            log: Log(category: "tests", sink: sink, minimumLevel: .debug)
        )
    }

    /// Starts the connection, accepts its first socket, and returns it once the connection is open. Without an
    /// authenticator only.
    func open() async throws -> ScriptedSocket {
        await connection.start()
        let socket = try await server.nextSocket()
        socket.accept()
        await connection.waitUntil(.open)
        return socket
    }

    /// Starts the connection with a network, and returns its first socket open, once the connection is watching
    /// the network and some time has passed on it, so that a change from here is later than the socket.
    func openOnNetwork() async throws -> ScriptedSocket {
        let socket = try await open()
        #expect(await eventually { network?.watcherCount == 1 })
        clock.advance(by: .seconds(5))
        return socket
    }

    /// Fails the socket the connection is opening or has open, then waits until the connection waits to retry, and
    /// for its timer.
    func fail(_ socket: ScriptedSocket, with error: RealtimeError = .connectionFailed(.cannotConnectToHost)) async {
        socket.fail(with: error)
        await connection.waitUntil { $0.isWaitingToRetry }
        await clock.waitForSleepers(count: 1)
    }
}

extension WebSocketConnection {
    /// Returns once the connection's state matches `predicate`; at once when it already does.
    nonisolated func waitUntil(_ predicate: (State) -> Bool) async {
        for await state in stateUpdates() where predicate(state) {
            return
        }
    }

    /// Returns once the connection's state is `expected`; at once when it already is.
    nonisolated func waitUntil(_ expected: State) async {
        await waitUntil { $0 == expected }
    }
}

extension WebSocketConnection.State {
    /// Whether the connection waits to retry, whenever and after whatever.
    var isWaitingToRetry: Bool {
        if case .waitingToRetry = self { true } else { false }
    }

    /// The failure the connection waits to retry after, if it does.
    var retryReason: RealtimeError? {
        if case .waitingToRetry(_, let reason) = self { reason } else { nil }
    }

    /// The date of the next attempt, if the connection waits to retry.
    var retryDate: Date? {
        if case .waitingToRetry(let date, _) = self { date } else { nil }
    }
}

/// A log sink that moves a clock on the first time a line is written, as if that much time passed just as the code
/// under test wrote it: the way to land a move of the clock between two steps of the code's own, which no test can
/// time from outside.
final class ClockMovingLogSink: LogSink {
    private let clock: ManualClock
    private let step: Duration
    private let line: String
    private let hasMoved = Mutex(false)

    /// Moves `clock` on by `step` the first time an entry's message is `line`.
    init(moving clock: ManualClock, by step: Duration, when line: String) {
        self.clock = clock
        self.step = step
        self.line = line
    }

    func record(_ entry: LogEntry) {
        guard entry.message == line else {
            return
        }
        let isFirst = hasMoved.withLock { hasMoved in
            defer { hasMoved = true }
            return !hasMoved
        }
        if isFirst {
            clock.advance(by: step)
        }
    }
}

/// Counts events across tasks.
final class Counter: Sendable {
    private let count = Mutex(0)

    /// Adds one.
    func increment() {
        count.withLock { $0 += 1 }
    }

    var value: Int {
        count.withLock { $0 }
    }
}

/// Answers the server's challenge with "response:" and the challenge, and counts the sockets it authenticated.
struct ChallengeAuthenticator: SocketAuthenticator {
    let runs = Counter()

    func authenticate(_ socket: PendingSocket) async throws {
        runs.increment()
        guard case .text(let challenge) = try await socket.receive() else {
            throw RealtimeError.authenticationRejected
        }
        try await socket.send(.text("response:\(challenge)"))
    }
}

/// An authenticator that runs a closure.
struct ClosureAuthenticator: SocketAuthenticator {
    let body: @Sendable (PendingSocket) async throws -> Void

    func authenticate(_ socket: PendingSocket) async throws {
        try await body(socket)
    }
}

/// An error of the app's own, as an authenticator might throw.
struct TokenExpired: Error {}

/// A wait that ignores cancellation, as a stuck operation does: it ends only when the test opens the gate.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    /// How many tasks wait at the gate.
    var waiterCount: Int {
        state.withLock { $0.waiters.count }
    }

    /// Waits until the gate opens, whether or not the task is cancelled meanwhile.
    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let isOpen = state.withLock { state in
                if !state.isOpen {
                    state.waiters.append(continuation)
                }
                return state.isOpen
            }
            if isOpen {
                continuation.resume()
            }
        }
    }

    /// Opens the gate: every wait ends, and later ones end at once.
    func open() {
        let waiters = state.withLock { state in
            state.isOpen = true
            defer { state.waiters = [] }
            return state.waiters
        }
        waiters.forEach { $0.resume() }
    }
}

/// A connector that ignores cancellation: each socket opens only when the test opens its gate, even after the
/// connection has given up on it.
final class StubbornConnector: WebSocketConnector {
    let gate = Gate()
    private let opened = Mutex<[ScriptedSocket]>([])

    /// Every socket the connector has returned, oldest first.
    var sockets: [ScriptedSocket] {
        opened.withLock { $0 }
    }

    func connect(_ request: URLRequest) async throws(RealtimeError) -> any WebSocket {
        await gate.wait()
        let socket = ScriptedSocket(request: request)
        socket.accept()
        opened.withLock { $0.append(socket) }
        return socket
    }

    /// Its sockets always take the same way.
    func networkRouteChanges() -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }
}
