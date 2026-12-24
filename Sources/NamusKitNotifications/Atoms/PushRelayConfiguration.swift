import Foundation

/// Where an app's push relay is, the keys it seals to, and the labels its format is bound to.
///
/// Nothing here has a default: each app names its own relay, pins its keys and uses the labels its relay expects, so
/// no app's choices sit in the kit.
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
///     )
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
    /// How long a request waits for its answer before it counts as having none.
    public let requestTimeout: Duration

    /// Creates a configuration.
    ///
    /// - Parameters:
    ///   - endpoint: The URL every request is posted to, an absolute `https` URL.
    ///   - serverKeys: The relay's keys, in order: the one in use first.
    ///   - labels: The labels the relay's format is bound to.
    ///   - requestTimeout: How long a request waits for its answer; 15 seconds by default.
    /// - Precondition: `serverKeys` isn't empty.
    public init(
        endpoint: URL,
        serverKeys: [PushServerKey],
        labels: Labels,
        requestTimeout: Duration = .seconds(15)
    ) {
        precondition(!serverKeys.isEmpty, "A push relay needs at least one key to seal to.")
        self.endpoint = endpoint
        self.serverKeys = serverKeys
        self.labels = labels
        self.requestTimeout = requestTimeout
    }
}
