import Foundation

extension WebSocketConnection {
    /// Where a connection is in its life: closed, connecting, open, or waiting to try again.
    ///
    /// Read the current state from ``WebSocketConnection/state``, and follow it with
    /// ``WebSocketConnection/stateUpdates()``.
    public enum State: Sendable, Hashable {
        /// Not connected, and not trying to be: not started yet, stopped, or ended by a failure that trying again
        /// won't fix, or by the retry policy's last attempt.
        ///
        /// The error says why: ``RealtimeError/stopped`` before ``WebSocketConnection/start()`` and after
        /// ``WebSocketConnection/stop()``, otherwise how the connection failed. Call ``WebSocketConnection/start()``
        /// to try again.
        case closed(RealtimeError)

        /// Opening a socket, and authenticating it when the connection has a ``SocketAuthenticator``.
        case connecting

        /// A socket is open, and authenticated: messages go out as they're sent.
        ///
        /// The connection stays open through a network handover, as the new socket takes over only once it's ready.
        case open

        /// The last attempt failed, or the open socket dropped: the connection tries again at the date, by the
        /// device's clock.
        ///
        /// The error says how the last attempt failed, or why the socket dropped.
        case waitingToRetry(until: Date, after: RealtimeError)

        /// The device has no usable network: the connection tries again as soon as one comes.
        case waitingForNetwork
    }
}

extension WebSocketConnection.State: CustomStringConvertible {
    /// The state's name, such as "waiting to retry": free of anything that could identify a person, so it can be
    /// logged.
    public var description: String {
        switch self {
        case .closed: "closed"
        case .connecting: "connecting"
        case .open: "open"
        case .waitingToRetry: "waiting to retry"
        case .waitingForNetwork: "waiting for network"
        }
    }
}
