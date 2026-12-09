/// The private route a ready Tor client offers: the SOCKS5 proxy that carries the app's connections through Tor.
///
/// Make URL sessions on it with ``makeSessionConfiguration(from:isolationKey:)``, which leaves name resolution to the
/// proxy so no host name is looked up outside Tor. A route is a value: compare two to learn whether the proxy moved,
/// as it can when the client restarts on another port.
public struct TorRoute: Sendable, Hashable {
    /// The proxy that carries connections through Tor.
    public var proxy: SOCKSProxy

    /// Creates a route through the proxy at `proxy`.
    ///
    /// - Parameter proxy: Where the Tor client's SOCKS5 proxy listens.
    public init(proxy: SOCKSProxy) {
        self.proxy = proxy
    }
}
