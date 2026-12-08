import Foundation

/// Opens a socket and authenticates it, each within its timeout: what every attempt and every handover does.
struct SocketOpening: Sendable {
    /// A socket that opened and authenticated, with the messages its authenticator forwarded to the app.
    struct Opened: Sendable {
        let socket: any WebSocket
        let forwarded: [SocketMessage]
    }

    let request: URLRequest
    let connector: any WebSocketConnector
    let authenticator: (any Authenticator)?
    let authenticationTimeout: Duration
    let timeline: Timeline

    /// Opens a socket within `openTimeout`, then runs the authenticator on it within the authentication timeout.
    ///
    /// A socket that opens too late, or fails its authentication, is closed. A cancelled task ends the opening with
    /// ``RealtimeError/cancelled``.
    func open(within openTimeout: Duration) async -> Result<Opened, RealtimeError> {
        let socket: any WebSocket
        do throws(RealtimeError) {
            socket = try await withDeadline(
                openTimeout,
                on: timeline,
                discard: { $0.close() },
                operation: { [connector, request] () async throws(RealtimeError) -> any WebSocket in
                    try await connector.connect(request)
                }
            )
        } catch {
            return .failure(error)
        }
        guard let authenticator else {
            return .success(Opened(socket: socket, forwarded: []))
        }
        let pending = PendingSocket(socket: socket, request: request)
        do throws(RealtimeError) {
            try await withDeadline(
                authenticationTimeout,
                on: timeline,
                onTimeout: { socket.close() },
                operation: { () async throws(RealtimeError) in
                    try await pending.authenticate(with: authenticator)
                }
            )
        } catch {
            socket.close()
            return .failure(error)
        }
        return .success(Opened(socket: socket, forwarded: pending.finish()))
    }
}
