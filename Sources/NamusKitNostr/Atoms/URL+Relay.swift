import Foundation

extension URL {
    /// Whether this names a relay: a `ws` or `wss` URL with a host. What a link's relay hints and a request's `relay`
    /// tags hold, never a word such as `ALL_RELAYS` or a web page's address.
    var isRelayURL: Bool {
        guard let scheme = scheme?.lowercased(), let host = host(percentEncoded: true) else { return false }
        return (scheme == "ws" || scheme == "wss") && !host.isEmpty
    }
}
