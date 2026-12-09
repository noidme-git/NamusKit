import Foundation
import Network

extension TorRoute {
    /// A session configuration whose connections, HTTP and WebSocket alike, all go through this route's proxy.
    ///
    /// The proxy is set as a SOCKS5 proxy that never fails over to a direct connection, so a connection the proxy
    /// can't make fails instead of leaving the device directly. Host names go to the proxy unresolved and Tor looks
    /// them up at its exit, so no name is looked up on the device's own network.
    ///
    /// The configuration also keeps nothing that links one request to another: no cookies, cache or credentials.
    ///
    /// ```swift
    /// let session = URLSession(configuration: route.makeSessionConfiguration())
    /// let socket = session.webSocketTask(with: url)
    /// ```
    ///
    /// - Parameters:
    ///   - base: The configuration to start from; it isn't changed. An ephemeral one by default. Its own proxy settings
    ///     are replaced.
    ///   - isolationKey: Keeps this configuration's traffic on Tor circuits of its own: sessions with different keys
    ///     never share a circuit, so an exit can't link them, as for two accounts. Nil shares circuits with every
    ///     other session without a key. The key goes only to the local proxy, as its SOCKS5 credential.
    public func makeSessionConfiguration(
        from base: URLSessionConfiguration = .ephemeral,
        isolationKey: String? = nil
    ) -> URLSessionConfiguration {
        let configuration = (base.copy() as? URLSessionConfiguration) ?? .ephemeral
        var proxyConfiguration = ProxyConfiguration(socksv5Proxy: .hostPort(
            host: NWEndpoint.Host(proxy.host),
            port: NWEndpoint.Port(rawValue: proxy.port) ?? .any
        ))
        proxyConfiguration.allowFailover = false
        proxyConfiguration.matchDomains = []
        proxyConfiguration.excludedDomains = []
        if let isolationKey {
            proxyConfiguration.applyCredential(username: isolationKey, password: isolationKey)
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
