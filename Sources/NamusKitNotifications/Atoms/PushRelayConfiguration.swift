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
///     labels: .init(request: Data("example-push/v1/req".utf8), answer: Data("example-push/v1/resp".utf8))
/// )
/// ```
public struct PushRelayConfiguration: Sendable {
    /// The labels a relay's format is bound to. A request sealed under one request label never opens under another,
    /// and an answer sealed under one answer label never opens under another, so two relays, or two versions of one,
    /// can't be confused.
    public struct Labels: Sendable, Hashable {
        /// The HPKE info every request is sealed with.
        public let request: Data
        /// The exporter context of the 32-byte key each request's answer is sealed with.
        public let answer: Data

        /// Creates the labels.
        ///
        /// - Parameters:
        ///   - request: The HPKE info the relay opens requests with.
        ///   - answer: The exporter context the relay derives each answer's key with.
        public init(request: some DataProtocol, answer: some DataProtocol) {
            self.request = Data(request)
            self.answer = Data(answer)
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
