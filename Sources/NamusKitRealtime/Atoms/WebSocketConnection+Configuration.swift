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
        ///   and closes. A socket that drops before it has been open for ``stableConnectionTime`` counts as one more
        ///   failed attempt; one that stayed up that long starts the count again. At `Int.max`, the connection never
        ///   gives up.
        /// - The waits grow from ``NamusKitAPI/RetryPolicy/initialDelay`` by ``NamusKitAPI/RetryPolicy/multiplier``
        ///   up to ``NamusKitAPI/RetryPolicy/maximumDelay``, made partly random by ``NamusKitAPI/RetryPolicy/jitter``.
        ///   After a server closes with 1012 (Service Restart) or 1013 (Try Again Later), the wait is fully random,
        ///   so that the clients of a restarting server don't all come back together.
        /// - A handshake refused with a status outside ``NamusKitAPI/RetryPolicy/retryableStatusCodes`` closes the
        ///   connection. A `Retry-After` header sets the shortest wait, up to
        ///   ``NamusKitAPI/RetryPolicy/maximumRetryAfter``: a server asking for longer is tried again after that
        ///   maximum, not given up on.
        ///
        /// What closes the connection: a handshake refused with a status the policy doesn't retry (by default any
        /// 4xx but 408 and 429, and 501 and 505), a close code in ``nonRetryableCloseCodes``, an invalid URL, an
        /// authentication the server rejected, and the policy's last attempt. Anything else is worth trying again: a
        /// lost or refused connection, a timeout, a server closing the socket, or an authentication that failed.
        public var retryPolicy: RetryPolicy

        /// How long the opening handshake may take before the attempt fails with ``RealtimeError/timedOut``.
        ///
        /// Each failed attempt in a row doubles the next attempt's timeout, up to four times this, so a slow network
        /// gets through in the end.
        public var handshakeTimeout: Duration

        /// How long the authenticator may take on a new socket before the attempt fails with
        /// ``RealtimeError/timedOut``.
        public var authenticationTimeout: Duration

        /// How often the connection pings the server while its socket is quiet, or `nil` to send no pings.
        ///
        /// Traffic shows the socket is alive as well as a pong does, so a ping is due only an interval after the
        /// socket last received a message, finished a write, or answered a ping. A ping is missed when its pong doesn't
        /// come within the interval and nothing else came from the socket meanwhile.
        public var pingInterval: Duration?

        /// How many pings in a row may be missed before the connection takes its socket as dead, closes it and
        /// reconnects.
        ///
        /// A write in progress, such as a large message on a slow uplink, holds the pings off for up to this many
        /// intervals.
        public var missedPingLimit: Int

        /// How long a socket must stay open for the connection to count it as a success, and start counting failed
        /// attempts again.
        ///
        /// A server that accepts sockets and drops them at once, as when it's overloaded or restarting, then meets
        /// growing waits instead of a reconnect every second.
        public var stableConnectionTime: Duration

        /// How many messages may wait to be written, the one being written not included; at least 1.
        public var sendQueueCapacity: Int

        /// What happens to a message sent while ``sendQueueCapacity`` messages are already waiting.
        public var overflowPolicy: OverflowPolicy

        /// How many times one message is written before its ``WebSocketConnection/send(_:)`` fails; at least 1.
        ///
        /// A message whose write fails is written again on the next socket, first in the queue. One that fails this
        /// many times, such as a message larger than the server takes, fails with the socket's last error, and the
        /// queue goes on, so it can't hold up the messages behind it.
        public var maximumWriteAttempts: Int

        /// How many received messages may wait for the app to read them; at least 1.
        ///
        /// While that many wait, the connection stops reading from its socket, so a server sending faster than the app
        /// reads is slowed down by the network instead of filling memory.
        public var receiveQueueCapacity: Int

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
        public var nonRetryableCloseCodes: Set<Int>

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - retryPolicy: When the connection tries again, and how long it waits first. By default it never gives
        ///     up on a failure that may pass, and waits from about a second up to half a minute, each wait random
        ///     between half and all of its backoff; a server may ask for up to five minutes with `Retry-After`. It
        ///     retries a handshake refused with 408, 429, or any 5xx but 501 and 505.
        ///   - handshakeTimeout: How long the opening handshake may take; 15 seconds by default.
        ///   - authenticationTimeout: How long the authenticator may take; 10 seconds by default.
        ///   - pingInterval: How long the socket may be quiet before a ping, or `nil` for no pings; 15 seconds by
        ///     default.
        ///   - missedPingLimit: How many pings in a row may be missed; 2 by default.
        ///   - stableConnectionTime: How long a socket must stay open to count as a success; 30 seconds by default.
        ///   - sendQueueCapacity: How many messages may wait to be written; 100 by default.
        ///   - overflowPolicy: What happens to a message sent while the queue is full; refused by default.
        ///   - maximumWriteAttempts: How many times one message is written before its send fails; 3 by default.
        ///   - receiveQueueCapacity: How many received messages may wait for the app; 100 by default.
        ///   - networkSettleTime: How long a new network must hold before the connection moves to it; 1 second by
        ///     default.
        ///   - handoverDrainTime: How long an old socket goes on delivering after a handover; 2 seconds by default.
        ///   - nonRetryableCloseCodes: The close codes after which the connection doesn't reconnect; none by default.
        public init(
            retryPolicy: RetryPolicy = RetryPolicy(
                maximumAttempts: .max,
                initialDelay: .seconds(1),
                maximumDelay: .seconds(30),
                multiplier: 2,
                jitter: 0.5,
                maximumRetryAfter: .seconds(300),
                retryableStatusCodes: Self.retryableHandshakeStatusCodes
            ),
            handshakeTimeout: Duration = .seconds(15),
            authenticationTimeout: Duration = .seconds(10),
            pingInterval: Duration? = .seconds(15),
            missedPingLimit: Int = 2,
            stableConnectionTime: Duration = .seconds(30),
            sendQueueCapacity: Int = 100,
            overflowPolicy: OverflowPolicy = .refuseNew,
            maximumWriteAttempts: Int = 3,
            receiveQueueCapacity: Int = 100,
            networkSettleTime: Duration = .seconds(1),
            handoverDrainTime: Duration = .seconds(2),
            nonRetryableCloseCodes: Set<Int> = []
        ) {
            self.retryPolicy = retryPolicy
            self.handshakeTimeout = handshakeTimeout
            self.authenticationTimeout = authenticationTimeout
            self.pingInterval = pingInterval
            self.missedPingLimit = missedPingLimit
            self.stableConnectionTime = stableConnectionTime
            self.sendQueueCapacity = sendQueueCapacity
            self.overflowPolicy = overflowPolicy
            self.maximumWriteAttempts = maximumWriteAttempts
            self.receiveQueueCapacity = receiveQueueCapacity
            self.networkSettleTime = networkSettleTime
            self.handoverDrainTime = handoverDrainTime
            self.nonRetryableCloseCodes = nonRetryableCloseCodes
        }

        /// The handshake statuses worth trying again for: 408 (Request Timeout), 429 (Too Many Requests), and every
        /// server error but 501 (Not Implemented) and 505 (HTTP Version Not Supported), which another attempt would
        /// meet again.
        ///
        /// Wider than a request's defaults, because a connection is meant to stay up: it covers 511 (Network
        /// Authentication Required), which captive portals send, and the 52x and 530 statuses CDNs send while an
        /// origin is down.
        public static let retryableHandshakeStatusCodes: Set<Int> = Set([408, 429] + (500...599))
            .subtracting([501, 505])
    }

    /// What happens to a message sent while the connection's send queue is full.
    public enum OverflowPolicy: Sendable, Hashable {
        /// The oldest waiting message is dropped to make room: its ``WebSocketConnection/send(_:)`` throws
        /// ``RealtimeError/queueFull``. Suits messages that only matter while fresh, such as presence or typing.
        case dropOldest

        /// The new message is refused: its ``WebSocketConnection/send(_:)`` throws ``RealtimeError/queueFull`` at once,
        /// and every waiting message keeps its place.
        case refuseNew
    }
}
