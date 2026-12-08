import NamusKitAPI

extension WebSocketConnection {
    /// How a connection retries, checks its socket, queues messages and moves between networks.
    public struct Configuration: Sendable, Equatable {
        /// When the connection tries again after a failed attempt or a dropped socket, and how long it waits first.
        ///
        /// The connection reads the policy as ``NamusKitAPI/APIClient`` does for requests, with attempts in a row in
        /// place of a request's attempts:
        ///
        /// - ``NamusKitAPI/RetryPolicy/maximumAttempts`` is the most attempts in a row before the connection gives up
        ///   and closes. The count starts again whenever a socket opens; at `Int.max`, the connection never gives up.
        /// - The waits grow from ``NamusKitAPI/RetryPolicy/initialDelay`` by ``NamusKitAPI/RetryPolicy/multiplier``
        ///   up to ``NamusKitAPI/RetryPolicy/maximumDelay``, made partly random by ``NamusKitAPI/RetryPolicy/jitter``.
        /// - A handshake refused with a status outside ``NamusKitAPI/RetryPolicy/retryableStatusCodes``, such as 401
        ///   or 404, closes the connection. A `Retry-After` header sets the shortest wait, and one longer than
        ///   ``NamusKitAPI/RetryPolicy/maximumRetryAfter`` closes the connection.
        ///
        /// Other failures are worth trying again: a lost or refused connection, a timeout, a server closing the
        /// socket (unless with one of ``finalCloseCodes``), or an authentication that failed. An invalid URL and an
        /// authentication the server rejected close the connection.
        public var retryPolicy: RetryPolicy

        /// How long the opening handshake may take before the attempt fails with ``RealtimeError/timedOut``.
        ///
        /// Each failed attempt in a row doubles the next attempt's timeout, up to four times this, so a slow network
        /// gets through in the end.
        public var openTimeout: Duration

        /// How long the authenticator may take on a new socket before the attempt fails with
        /// ``RealtimeError/timedOut``.
        public var authenticationTimeout: Duration

        /// How often the connection pings the server while it's open, or `nil` to send no pings.
        ///
        /// A ping that isn't answered before the next one is due counts as missed.
        public var heartbeatInterval: Duration?

        /// How many pings in a row may go unanswered before the connection takes its socket as dead, closes it and
        /// reconnects.
        public var missedHeartbeatLimit: Int

        /// How many messages may wait while the connection isn't open; at least 1.
        ///
        /// While it's open, every message is taken and written in turn.
        public var queueCapacity: Int

        /// What happens to a message sent while ``queueCapacity`` messages are already waiting.
        public var overflowPolicy: OverflowPolicy

        /// How long a new network must hold before the connection moves to it.
        ///
        /// The system reports paths in bursts while a device moves between networks, so a network that comes and goes
        /// again within this time is no change.
        public var networkSettleTime: Duration

        /// How long an old socket goes on delivering what the server sent it after a handover, before it's closed.
        public var handoverDrainTime: Duration

        /// The close codes (RFC 6455, section 7.4) after which the connection doesn't reconnect, but closes.
        ///
        /// Servers use them to say "don't come back", such as an application code in 4000–4999 for revoked access.
        /// Empty by default: the connection reconnects whatever code the server closes with.
        public var finalCloseCodes: Set<Int>

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - retryPolicy: When the connection tries again, and how long it waits first. By default it never gives
        ///     up, and waits from about a second up to half a minute, each wait random between half and all of its
        ///     backoff; a server may ask for up to five minutes with `Retry-After`.
        ///   - openTimeout: How long the opening handshake may take; 15 seconds by default.
        ///   - authenticationTimeout: How long the authenticator may take; 10 seconds by default.
        ///   - heartbeatInterval: How often to ping the server while open, or `nil` for no pings; 15 seconds by
        ///     default.
        ///   - missedHeartbeatLimit: How many pings in a row may go unanswered; 2 by default.
        ///   - queueCapacity: How many messages may wait while the connection isn't open; 100 by default.
        ///   - overflowPolicy: What happens to a message sent while the queue is full; refused by default.
        ///   - networkSettleTime: How long a new network must hold before the connection moves to it; 1 second by
        ///     default.
        ///   - handoverDrainTime: How long an old socket goes on delivering after a handover; 2 seconds by default.
        ///   - finalCloseCodes: The close codes after which the connection doesn't reconnect; none by default.
        public init(
            retryPolicy: RetryPolicy = RetryPolicy(
                maximumAttempts: .max,
                initialDelay: .seconds(1),
                maximumDelay: .seconds(30),
                multiplier: 2,
                jitter: 0.5,
                maximumRetryAfter: .seconds(300)
            ),
            openTimeout: Duration = .seconds(15),
            authenticationTimeout: Duration = .seconds(10),
            heartbeatInterval: Duration? = .seconds(15),
            missedHeartbeatLimit: Int = 2,
            queueCapacity: Int = 100,
            overflowPolicy: OverflowPolicy = .refuseNew,
            networkSettleTime: Duration = .seconds(1),
            handoverDrainTime: Duration = .seconds(2),
            finalCloseCodes: Set<Int> = []
        ) {
            self.retryPolicy = retryPolicy
            self.openTimeout = openTimeout
            self.authenticationTimeout = authenticationTimeout
            self.heartbeatInterval = heartbeatInterval
            self.missedHeartbeatLimit = missedHeartbeatLimit
            self.queueCapacity = queueCapacity
            self.overflowPolicy = overflowPolicy
            self.networkSettleTime = networkSettleTime
            self.handoverDrainTime = handoverDrainTime
            self.finalCloseCodes = finalCloseCodes
        }
    }

    /// What happens to a message sent while the connection's queue is full.
    public enum OverflowPolicy: Sendable, Hashable {
        /// The oldest waiting message is dropped to make room: its ``WebSocketConnection/send(_:)`` throws
        /// ``RealtimeError/queueFull``. Suits messages that only matter while fresh, such as presence or typing.
        case dropOldest

        /// The new message is refused: its ``WebSocketConnection/send(_:)`` throws ``RealtimeError/queueFull`` at once,
        /// and every waiting message keeps its place.
        case refuseNew
    }
}
