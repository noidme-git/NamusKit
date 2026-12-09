/// Where a SOCKS5 proxy listens: the local address a Tor client accepts the app's connections on.
///
/// A ready client offers its proxy in ``TorState/ready(_:)``. Compare two proxies to learn whether it moved, as it can
/// when the client restarts on another port. A proxy is an address on this device, but it's still an address: never
/// write it to a log.
public struct SOCKSProxy: Sendable, Hashable {
    /// The proxy's host: an IP address, such as `127.0.0.1` or `::1`, or a host name. Never empty.
    public let host: String
    /// The proxy's TCP port, from 1 to 65535.
    public let port: UInt16

    /// Creates a proxy address, or nil when it names no particular proxy: an empty host, or port 0.
    ///
    /// - Parameters:
    ///   - host: An IP address, such as `127.0.0.1` or `::1`, or a host name.
    ///   - port: The TCP port the proxy listens on, from 1 to 65535.
    public init?(host: String, port: UInt16) {
        guard !host.isEmpty, port != 0 else { return nil }
        self.host = host
        self.port = port
    }

    /// A proxy whose host and port are known to be valid, such as a constant.
    init(checkedHost host: String, port: UInt16) {
        precondition(!host.isEmpty && port != 0, "A proxy needs a host and a port other than 0")
        self.host = host
        self.port = port
    }

    /// Tor's usual SOCKS5 proxy, `127.0.0.1:9050`.
    @usableFromInline static let standardTor = SOCKSProxy(checkedHost: "127.0.0.1", port: 9050)

    /// A proxy on this device's IPv4 loopback address, `127.0.0.1`, or nil for port 0.
    ///
    /// - Parameter port: The TCP port the proxy listens on, from 1 to 65535.
    public static func loopback(port: UInt16) -> SOCKSProxy? {
        SOCKSProxy(host: "127.0.0.1", port: port)
    }
}
