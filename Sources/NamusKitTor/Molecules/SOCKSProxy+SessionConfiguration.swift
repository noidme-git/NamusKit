import Foundation
import Network

extension SOCKSProxy {
    /// A session configuration whose connections, HTTP and WebSocket alike, are all set to go through this proxy.
    ///
    /// The proxy is set as the configuration's only proxy, a SOCKS5 one for every domain, with failover to a direct
    /// connection turned off, so a connection the proxy can't make is meant to fail rather than leave the device
    /// directly. The configuration also keeps nothing that links one request to another: no cookies, cache or
    /// credentials.
    ///
    /// Three things haven't been checked on a device yet, so don't promise them to people: that host names reach the
    /// proxy unresolved, so none is looked up on the device's own network; how HTTP/3 (QUIC, over UDP, which a SOCKS5
    /// proxy for Tor can't carry) behaves; and that a WebSocket's traffic follows the proxy as a data task's does. The
    /// kit's documentation describes the packet capture that checks all three.
    ///
    /// ```swift
    /// let session = URLSession(configuration: proxy.makeSessionConfiguration())
    /// ```
    ///
    /// - Parameters:
    ///   - base: The configuration to start from; it isn't changed. An ephemeral one by default. Its own proxy settings
    ///     are replaced, and so are its cookie, cache and credential settings.
    ///   - isolationKey: Keeps this configuration's traffic on Tor circuits of its own: sessions with different keys
    ///     never share a circuit, so an exit can't link them, as for two accounts. Nil shares circuits with every
    ///     other session without a key. The key goes only to the local proxy, as its SOCKS5 credential.
    public func makeSessionConfiguration(
        from base: URLSessionConfiguration = .ephemeral,
        isolationKey: String? = nil
    ) -> URLSessionConfiguration {
        makeSessionConfiguration(from: base, isolationKey: isolationKey) { proxy, username, password in
            proxy.applyCredential(username: username, password: password)
        }
    }

    /// A session configuration through this proxy, as ``makeSessionConfiguration(from:isolationKey:)`` makes it, with
    /// the call that sets the proxy's credential given, so a test can see the isolation key reach it.
    ///
    /// - Parameter applyCredential: Sets the proxy configuration's SOCKS5 user name and password.
    func makeSessionConfiguration(
        from base: URLSessionConfiguration,
        isolationKey: String?,
        applyCredential: (ProxyConfiguration, _ username: String, _ password: String) -> Void
    ) -> URLSessionConfiguration {
        let configuration = (base.copy() as? URLSessionConfiguration) ?? .ephemeral
        var proxyConfiguration = ProxyConfiguration(socksv5Proxy: .hostPort(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(integerLiteral: port)
        ))
        proxyConfiguration.allowFailover = false
        proxyConfiguration.matchDomains = []
        proxyConfiguration.excludedDomains = []
        if let isolationKey {
            applyCredential(proxyConfiguration, isolationKey, isolationKey)
        }
        configuration.connectionProxyDictionary = nil
        configuration.proxyConfigurations = [proxyConfiguration]
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        return configuration
    }
}
