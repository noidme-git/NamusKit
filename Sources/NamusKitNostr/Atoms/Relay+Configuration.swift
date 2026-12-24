import NamusKitRealtime

extension Relay {
    /// How a relay connects, waits for answers, presents credentials, remembers events and which it delivers.
    public struct Configuration: Sendable, Equatable {
        /// How the relay's connection retries, checks its socket, queues messages and moves between networks.
        public var connection: WebSocketConnection.Configuration

        /// How long ``Relay/publish(_:priority:)`` waits for the relay's answer once the event has its write, counting
        /// the time it waits in the connection's queue, before it returns ``PublishOutcome/timedOut``. The wait for the
        /// write comes before it, at most the pacing's ``Relay/Pacing/maximumWait``.
        public var publishTimeout: Duration

        /// How long a new socket waits for the relay's challenge (NIP-42) before it restores its subscriptions, when
        /// the relay has credentials; zero not to wait.
        ///
        /// Relays that want credentials usually send their challenge as the socket opens. Waiting for it lets the
        /// subscriptions go out with the credentials accepted, instead of being refused and sent again once the
        /// challenge comes. A relay that sends none costs this long on every new socket.
        ///
        /// When it's more than zero, the connection's NamusKitRealtime `authenticationTimeout` is lengthened by this
        /// wait and by ``credentialTimeout``, so a relay slow to challenge or to give its verdict never fails the
        /// attempt.
        public var challengeTimeout: Duration

        /// How long the logins to a challenge may take in all, from the challenge, their signers' signing and their
        /// proof tags included, until the relay's verdicts, and how long a refusal for want of credentials
        /// (`auth-required`) waits for a challenge on a socket that hasn't had one, before the refusal is final.
        ///
        /// Once this time passes, keys whose login isn't signed or has no verdict count as refused, their signers are
        /// asked no longer, and every later refusal for want of credentials on the same socket is final at once, until
        /// the relay challenges again.
        public var credentialTimeout: Duration

        /// How many keys one socket presents at most when the relay challenges it: the first given, each once.
        ///
        /// A relay may refuse a socket that presents more than it takes, and learns every key presented, so keys beyond
        /// this are left out, and logged.
        public var maxCredentialsPerSocket: Int

        /// How many event IDs each subscription remembers to deliver each event once.
        public var deduplicationCapacity: Int

        /// How many updates each subscription keeps for a reader that hasn't taken them yet.
        ///
        /// The relay reads its socket as fast as it can, so a slow reader can't hold up the relay's answers or other
        /// subscriptions. When a reader falls this far behind, the oldest updates it hasn't taken are dropped to make
        /// room, and the relay logs how many. Keep up, page large backlogs with ``Filter/limit`` and
        /// ``Filter/until``, or raise this for a reader that does slow work on each event.
        public var updateQueueCapacity: Int

        /// Whether a subscription drops an event that has expired when it comes (NIP-40), so it never reaches the
        /// reader; `true` by default.
        ///
        /// NIP-40 asks clients to ignore expired events, and relays delete them in their own time, so one may still
        /// send an event its sender meant to be gone. A view of what was, such as an archive, sets it to `false`, and
        /// is delivered them too. An event that expires once it's delivered is the reader's to drop: see
        /// ``Event/isExpired(at:)``. A ``RelayPool``'s fetch keeps to it too, leaving such an event out of a page
        /// only after paging by every event the relay sent, so a dropped event never ends a fetch early.
        public var dropsExpiredEvents: Bool

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - connection: How the connection retries and checks its socket; the connection's defaults by default.
        ///   - publishTimeout: How long a publish waits for the relay's answer; 10 seconds by default.
        ///   - challengeTimeout: How long a new socket waits for a challenge; zero by default.
        ///   - credentialTimeout: How long the logins to a challenge may take, signing and verdicts, or how long a
        ///     refusal for want of credentials waits for a challenge; 10 seconds by default.
        ///   - maxCredentialsPerSocket: How many keys one socket presents at most; 16 by default.
        ///   - deduplicationCapacity: How many event IDs each subscription remembers; 10,000 by default.
        ///   - updateQueueCapacity: How many updates each subscription keeps for its reader; 1,000 by default.
        ///   - dropsExpiredEvents: Whether a subscription drops an event that has expired when it comes; `true` by
        ///     default.
        public init(
            connection: WebSocketConnection.Configuration = WebSocketConnection.Configuration(),
            publishTimeout: Duration = .seconds(10),
            challengeTimeout: Duration = .zero,
            credentialTimeout: Duration = .seconds(10),
            maxCredentialsPerSocket: Int = 16,
            deduplicationCapacity: Int = 10_000,
            updateQueueCapacity: Int = 1_000,
            dropsExpiredEvents: Bool = true
        ) {
            self.connection = connection
            self.publishTimeout = publishTimeout
            self.challengeTimeout = challengeTimeout
            self.credentialTimeout = credentialTimeout
            self.maxCredentialsPerSocket = maxCredentialsPerSocket
            self.deduplicationCapacity = deduplicationCapacity
            self.updateQueueCapacity = updateQueueCapacity
            self.dropsExpiredEvents = dropsExpiredEvents
        }
    }
}
