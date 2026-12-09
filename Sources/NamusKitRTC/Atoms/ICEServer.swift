/// A STUN or TURN server a peer connection asks during ICE.
///
/// A STUN server tells the device its public address; a TURN server relays the media when no direct path works. The
/// URLs are checked as the server is made: each is a `stun:`, `stuns:`, `turn:` or `turns:` URL without spaces, and one
/// server holds STUN or TURN URLs, not both.
///
/// ```swift
/// let stun = ICEServer(urls: ["stun:stun.example.com:3478"])
/// let turn = ICEServer(urls: ["turn:turn.example.com:3478?transport=udp"], username: name, credential: password)
/// ```
///
/// Its description names the kind and the number of URLs, never a URL, a username or a credential.
public struct ICEServer: Sendable, Hashable, CustomStringConvertible {
    /// What a server does for ICE.
    public enum Kind: Sendable, Hashable {
        /// Tells the device its public address (a server-reflexive candidate).
        case stun
        /// Relays the media (a relay candidate).
        case turn
    }

    /// The server's URLs, such as `stun:stun.example.com:3478`.
    public let urls: [String]
    /// The username a TURN server takes, or nil.
    public let username: String?
    /// The credential a TURN server takes, or nil.
    public let credential: String?
    /// What the server does: STUN or TURN.
    public let kind: Kind

    /// Creates a server, or nil when `urls` is empty, holds a URL that isn't a STUN or TURN URL, or mixes the two.
    ///
    /// - Parameters:
    ///   - urls: The server's URLs, tried in order.
    ///   - username: The username a TURN server takes.
    ///   - credential: The credential a TURN server takes.
    public init?(urls: [String], username: String? = nil, credential: String? = nil) {
        let kinds = Set(urls.map(Self.kind(of:)))
        guard !urls.isEmpty, kinds.count == 1, let kind = kinds.first ?? nil else { return nil }
        self.urls = urls
        self.username = username
        self.credential = credential
        self.kind = kind
    }

    /// "ICEServer(turn, 2 URLs, with a credential)": never a URL, a username or a credential.
    public var description: String {
        let count = urls.count == 1 ? "1 URL" : "\(urls.count) URLs"
        let credentials = credential == nil ? "" : ", with a credential"
        return "ICEServer(\(kind == .stun ? "stun" : "turn"), \(count)\(credentials))"
    }

    /// The kind a URL names, or nil when it isn't a STUN or TURN URL with something after its scheme.
    static func kind(of url: String) -> Kind? {
        guard !url.contains(where: { $0.isWhitespace || $0.isNewline }) else { return nil }
        let parts = url.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        switch parts[0].lowercased() {
        case "stun", "stuns": return .stun
        case "turn", "turns": return .turn
        default: return nil
        }
    }
}
