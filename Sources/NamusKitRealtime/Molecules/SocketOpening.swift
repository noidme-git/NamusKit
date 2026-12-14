import Foundation
import NamusKitCore

/// Opens a socket and authenticates it, each within its timeout: what every attempt and every handover does.
struct SocketOpening: Sendable {
    /// A socket that opened and authenticated, with the messages its authenticator forwarded to the app.
    struct Opened: Sendable {
        let socket: any WebSocket
        let forwarded: [SocketMessage]
    }

    let request: URLRequest
    let connector: any WebSocketConnector
    let authenticator: (any SocketAuthenticator)?
    let authenticationTimeout: Duration
    let stopwatch: Stopwatch
    /// Where each stage's outcome is logged, under "realtime.opening".
    let log: Log

    /// Creates the opening every attempt and handover of a connection runs.
    ///
    /// - Parameter log: Where each stage's outcome is logged; the opening writes under "realtime.opening".
    init(
        request: URLRequest,
        connector: any WebSocketConnector,
        authenticator: (any SocketAuthenticator)?,
        authenticationTimeout: Duration,
        stopwatch: Stopwatch,
        log: Log = .disabled
    ) {
        self.request = request
        self.connector = connector
        self.authenticator = authenticator
        self.authenticationTimeout = authenticationTimeout
        self.stopwatch = stopwatch
        var log = log
        log.category = "realtime.opening"
        self.log = log
    }

    /// Opens a socket within `handshakeTimeout`, then runs the authenticator on it within the authentication timeout.
    ///
    /// A socket that opens too late, or fails its authentication, is closed. Each timeout ends the opening when it
    /// passes, even if the connector or the authenticator ignores its cancellation; a socket a connector still
    /// returns after that is closed. A cancelled task ends the opening with ``RealtimeError/cancelled``.
    func open(within handshakeTimeout: Duration) async -> Result<Opened, RealtimeError> {
        let socket: any WebSocket
        do throws(RealtimeError) {
            socket = try await Deadline.run(
                within: handshakeTimeout,
                on: stopwatch,
                orThrow: RealtimeError.init,
                onLateEnd: { late, _ in
                    // A socket that opens after the opening stopped waiting is closed rather than leaked.
                    if case .success(let socket) = late { socket.close() }
                },
                { [connector, request] () async throws(RealtimeError) -> any WebSocket in
                    try await connector.connect(request)
                }
            )
        } catch {
            log.debug("The handshake failed: \(public: error)")
            return .failure(error)
        }
        guard let authenticator else {
            log.debug("The handshake finished; no authentication to run")
            return .success(Opened(socket: socket, forwarded: []))
        }
        log.debug("The handshake finished; authenticating")
        let pending = PendingSocket(socket: socket, request: request)
        do throws(RealtimeError) {
            try await Deadline.run(within: authenticationTimeout, on: stopwatch, orThrow: RealtimeError.init) {
                () async throws(RealtimeError) in try await pending.authenticate(with: authenticator)
            }
        } catch {
            log.debug("The authentication failed: \(public: error)")
            _ = pending.finish()
            socket.close()
            return .failure(error)
        }
        log.debug("Authenticated")
        return .success(Opened(socket: socket, forwarded: pending.finish()))
    }
}
