import Foundation

/// A URL session and the path its traffic takes: through Tor, or directly.
///
/// ``TorSessions`` hands these out, so code that sends a request always knows how it goes, including when a
/// ``RoutingPolicy`` let it go directly because Tor failed.
public struct RoutedSession: Sendable {
    /// The path a session's traffic takes.
    public enum Path: Sendable, Hashable {
        /// Through Tor: servers see a Tor exit, not this device's address.
        case tor
        /// Directly, because the policy doesn't use Tor now (for example, the person hasn't asked to hide their
        /// address).
        case direct
        /// Directly, although the policy wanted Tor: Tor failed for the reason given, and the policy allows the direct
        /// route then. Servers see this device's address.
        case directAfterTorFailure(TorError)

        /// Whether servers see this device's network address on this path.
        public var revealsAddress: Bool {
            self != .tor
        }
    }

    /// The session to send requests on.
    public let session: URLSession
    /// The path the session's traffic takes.
    public let path: Path

    /// Creates a routed session.
    ///
    /// - Parameters:
    ///   - session: The session to send requests on.
    ///   - path: The path its traffic takes.
    public init(session: URLSession, path: Path) {
        self.session = session
        self.path = path
    }

    /// Makes a WebSocket task on the session, so the socket takes the same path as its requests. Resume it to connect.
    ///
    /// - Parameters:
    ///   - url: The socket's `ws` or `wss` URL.
    ///   - protocols: The subprotocols to offer the server, if any.
    public func webSocketTask(with url: URL, protocols: [String] = []) -> URLSessionWebSocketTask {
        session.webSocketTask(with: url, protocols: protocols)
    }
}
