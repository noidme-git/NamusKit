import NamusKitRealtime

extension Relay {
    /// How a relay connects, waits for answers, authenticates and remembers events.
    public struct Configuration: Sendable, Equatable {
        /// How the relay's connection retries, checks its socket, queues messages and moves between networks.
        public var connection: WebSocketConnection.Configuration

        /// How long ``Relay/publish(_:)`` waits for the relay's answer, counting the time the event waits to be
        /// written, before it returns ``PublishOutcome/timedOut``.
        public var publishTimeout: Duration

        /// How long a new socket waits for the relay's authentication challenge before it restores its
        /// subscriptions, when the relay has credentials; zero not to wait.
        ///
        /// Relays that want authentication usually send their challenge as the socket opens. Waiting for it lets the
        /// subscriptions go out authenticated, instead of being refused and sent again once the challenge comes. A
        /// relay that sends none costs this long on every new socket.
        public var challengeWait: Duration

        /// How many event IDs each subscription remembers to deliver each event once.
        public var deduplicationCapacity: Int

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - connection: How the connection retries and checks its socket; the connection's defaults by default.
        ///   - publishTimeout: How long a publish waits for the relay's answer; 10 seconds by default.
        ///   - challengeWait: How long a new socket waits for an authentication challenge; zero by default.
        ///   - deduplicationCapacity: How many event IDs each subscription remembers; 10,000 by default.
        public init(
            connection: WebSocketConnection.Configuration = WebSocketConnection.Configuration(),
            publishTimeout: Duration = .seconds(10),
            challengeWait: Duration = .zero,
            deduplicationCapacity: Int = 10_000
        ) {
            self.connection = connection
            self.publishTimeout = publishTimeout
            self.challengeWait = challengeWait
            self.deduplicationCapacity = deduplicationCapacity
        }
    }
}
