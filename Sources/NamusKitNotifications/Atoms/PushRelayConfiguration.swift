import Foundation

/// Where an app's push relay is, the keys it seals to, the labels its format is bound to, and the app's name there.
///
/// Nothing here has a default but the time limit, and the app's ID, which only an app that publishes a public pass
/// needs: each app names its own relay, pins its keys and uses the labels its relay expects, so no app's choices sit in
/// the kit.
///
/// ```swift
/// let configuration = PushRelayConfiguration(
///     endpoint: URL(string: "https://push.example.com/v1")!,
///     serverKeys: [
///         PushServerKey(id: 1, key: try PublicAgreementKey(base64URLEncoded: inUse)),
///         PushServerKey(id: 2, key: try PublicAgreementKey(base64URLEncoded: spare))
///     ],
///     labels: .init(
///         request: Data("example-push/v1/req".utf8),
///         answer: Data("example-push/v1/resp".utf8),
///         pass: Data("example-push/v1/pass".utf8),
///         lines: Data("example-push/v1/set".utf8)
///     ),
///     appID: "example"
/// )
/// ```
public struct PushRelayConfiguration: Sendable {
    /// The labels a relay's format is bound to: its requests and answers, and the push passes and requests of lines a
    /// ``PushPassBook`` makes for it. What's sealed or signed under one label never opens or checks under another, so
    /// two relays, or two versions of one, can't be confused.
    public struct Labels: Sendable, Hashable {
        /// The HPKE info every request is sealed with.
        public let request: Data
        /// The exporter context of the 32-byte key each request's answer is sealed with.
        public let answer: Data
        /// The HPKE info every pass is sealed with.
        public let pass: Data
        /// The label the signature of every request of lines begins with.
        public let lines: Data

        /// Creates the labels.
        ///
        /// - Parameters:
        ///   - request: The HPKE info the relay opens requests with.
        ///   - answer: The exporter context the relay derives each answer's key with.
        ///   - pass: The HPKE info the relay opens passes with.
        ///   - lines: The label the relay checks the signature of a request of lines with.
        public init(
            request: some DataProtocol,
            answer: some DataProtocol,
            pass: some DataProtocol,
            lines: some DataProtocol
        ) {
            self.request = Data(request)
            self.answer = Data(answer)
            self.pass = Data(pass)
            self.lines = Data(lines)
        }
    }

    /// The URL every request is posted to.
    public let endpoint: URL
    /// The relay's keys, in the order the relay moves through them: requests are sealed to the first until the relay
    /// answers that it has moved to the next.
    public let serverKeys: [PushServerKey]
    /// The labels the relay's format is bound to.
    public let labels: Labels
    /// The name the relay knows the app by, which a public pass carries so a relay that serves several apps knows whose
    /// it is; nil for an app that publishes no public pass.
    ///
    /// When the ID changes, a ``PushPassBook`` makes the public pass again for the new one. An app that stops
    /// publishing its public pass revokes ``PassAudience/everyone``, so the one its holders have counts no more. Until
    /// it does, a book whose configuration names no app ID leaves that pass due, and doesn't make it again.
    public let appID: String?
    /// How long a request waits for its answer before it counts as having none.
    public let requestTimeout: Duration

    /// Creates a configuration.
    ///
    /// - Parameters:
    ///   - endpoint: The URL every request is posted to, an absolute `https` URL.
    ///   - serverKeys: The relay's keys, in order: the one in use first.
    ///   - labels: The labels the relay's format is bound to.
    ///   - appID: The name the relay knows the app by, as relays name apps: a lowercase ASCII letter, then up to 31
    ///     lowercase letters, digits and "-". Nil, the default, for an app that publishes no public pass.
    ///   - requestTimeout: How long a request waits for its answer; 15 seconds by default.
    /// - Precondition: `serverKeys` isn't empty, and `appID`, when given, is a name as above.
    public init(
        endpoint: URL,
        serverKeys: [PushServerKey],
        labels: Labels,
        appID: String? = nil,
        requestTimeout: Duration = .seconds(15)
    ) {
        precondition(!serverKeys.isEmpty, "A push relay needs at least one key to seal to.")
        precondition(
            appID.map(Self.isAppID) ?? true,
            "An app's ID on its push relay is a lowercase letter, then up to 31 lowercase letters, digits and '-'."
        )
        self.endpoint = endpoint
        self.serverKeys = serverKeys
        self.labels = labels
        self.appID = appID
        self.requestTimeout = requestTimeout
    }

    /// The longest app ID a relay names an app by, in bytes, though a public pass has room for 64.
    private static let longestAppID = 32

    /// Whether `name` is an app's ID as relays name apps: a lowercase ASCII letter, then up to 31 lowercase letters,
    /// digits and "-".
    static func isAppID(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        guard let first = bytes.first, (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(first),
              bytes.count <= longestAppID else { return false }
        return bytes.allSatisfy { byte in
            (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
                || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
                || byte == UInt8(ascii: "-")
        }
    }
}
