/// Where a SOCKS5 proxy listens: the local address a Tor client accepts the app's connections on.
///
/// A proxy is an address on this device, but it's still an address: never write it to a log.
public struct SOCKSProxy: Sendable, Hashable {
    /// The proxy's host: an IP address, such as `127.0.0.1` or `::1`, or a host name.
    public var host: String
    /// The proxy's TCP port, from 1 to 65535.
    public var port: UInt16

    /// Creates a proxy address.
    ///
    /// - Parameters:
    ///   - host: An IP address, such as `127.0.0.1`, or a host name.
    ///   - port: The TCP port the proxy listens on.
    public init(host: String, port: UInt16) {
        self.host = host
        self.port = port
    }

    /// A proxy on this device's IPv4 loopback address, `127.0.0.1`, where an embedded Tor client listens.
    ///
    /// - Parameter port: The TCP port the proxy listens on.
    public static func loopback(port: UInt16) -> SOCKSProxy {
        SOCKSProxy(host: "127.0.0.1", port: port)
    }
}
