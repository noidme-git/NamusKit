import NamusKitRealtime

extension Relay {
    /// How a relay connects, waits for answers, presents credentials and remembers events.
    public struct Configuration: Sendable, Equatable {
        /// How the relay's connection retries, checks its socket, queues messages and moves between networks.
        public var connection: WebSocketConnection.Configuration

        /// How long ``Relay/publish(_:)`` waits for the relay's answer, counting the time the event waits to be
        /// written, before it returns ``PublishOutcome/timedOut``.
        public var publishTimeout: Duration

        /// How long a new socket waits for the relay's challenge (NIP-42) before it restores its subscriptions, when
        /// the relay has credentials; zero not to wait.
        ///
        /// Relays that want credentials usually send their challenge as the socket opens. Waiting for it lets the
        /// subscriptions go out with the credentials accepted, instead of being refused and sent again once the
        /// challenge comes. A relay that sends none costs this long on every new socket.
        public var challengeTimeout: Duration

        /// How long the relay waits for the relay's verdict on its credentials, and how long a refusal for want of
        /// credentials (`auth-required`) waits for a challenge on a socket that hasn't had one, before the refusal is
        /// final.
        public var credentialTimeout: Duration

        /// How many event IDs each subscription remembers to deliver each event once.
        public var deduplicationCapacity: Int

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - connection: How the connection retries and checks its socket; the connection's defaults by default.
        ///   - publishTimeout: How long a publish waits for the relay's answer; 10 seconds by default.
        ///   - challengeTimeout: How long a new socket waits for a challenge; zero by default.
        ///   - credentialTimeout: How long the relay waits for a verdict on its credentials, or for a challenge after
        ///     a refusal for want of them; 10 seconds by default.
        ///   - deduplicationCapacity: How many event IDs each subscription remembers; 10,000 by default.
        public init(
            connection: WebSocketConnection.Configuration = WebSocketConnection.Configuration(),
            publishTimeout: Duration = .seconds(10),
            challengeTimeout: Duration = .zero,
            credentialTimeout: Duration = .seconds(10),
            deduplicationCapacity: Int = 10_000
        ) {
            self.connection = connection
            self.publishTimeout = publishTimeout
            self.challengeTimeout = challengeTimeout
            self.credentialTimeout = credentialTimeout
            self.deduplicationCapacity = deduplicationCapacity
        }
    }
}
