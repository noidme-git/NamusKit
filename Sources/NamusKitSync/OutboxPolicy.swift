import Foundation

extension Outbox {
    /// When the outbox sends an item again, and when it gives up on it.
    ///
    /// Until a transport accepts an item, the outbox tries it again after each try, waiting longer every time
    /// (``backoff``). A transport that couldn't send it now, or was rate limited, doesn't count against it; one that
    /// refused it does, and the item fails once the transports have refused it ``maximumAttempts`` times. Once a
    /// transport has accepted it, the outbox doesn't send it again, with two exceptions:
    ///
    /// - A transport that doesn't keep what it accepts, such as a direct link, is backed up: when no delivery receipt
    ///   comes within ``fallbackDelay``, the item goes through a transport that keeps it.
    /// - With a ``redeliveryDelay``, an item a transport keeps but no delivery receipt comes for that long is sent once
    ///   more, for a transport that drops what it holds after a while.
    ///
    /// An item that isn't delivered within its ``lifetime`` fails as expired, accepted or not.
    ///
    /// ```swift
    /// // The server keeps items for 3 days: send one more copy after 2, and give up after 5.
    /// let policy = Outbox.Policy(lifetime: .seconds(5 * 86_400), redeliveryDelay: .seconds(2 * 86_400))
    /// ```
    public struct Policy: Sendable, Hashable {
        /// How long to wait before trying an item again that no transport has accepted.
        public var backoff: Backoff

        /// How many times the transports may refuse an item before it fails as refused; values below 1 count as 1.
        ///
        /// A try counts only when a transport refused the item and none was rate limited or couldn't send it just
        /// then (``SendOutcome/unavailable``). Tries that find no transport able to carry the item don't count either:
        /// those wait, and the item fails only when it expires.
        public var maximumAttempts: Int

        /// How long after it's added an item may go undelivered before it fails as expired.
        public var lifetime: Duration

        /// How long after a transport that keeps items accepts one, with no delivery receipt, the outbox sends it
        /// once more; nil never sends it again.
        ///
        /// Set it a little shorter than the time the transport keeps items, so the new copy is in place before the
        /// old one goes.
        public var redeliveryDelay: Duration?

        /// How long to wait for a delivery receipt after a transport that doesn't keep what it accepts takes an item,
        /// before sending the item through a transport that does.
        ///
        /// When no transport keeps what it accepts, items such a transport took wait for their receipts until they
        /// expire; call ``Outbox/resend(to:)`` when a link to their destination comes back.
        public var fallbackDelay: Duration

        /// How long a transport may take to answer a send before the outbox cancels it; nil waits however long it
        /// takes.
        ///
        /// A send cancelled this way counts as ``SendOutcome/unavailable`` unless the transport says it took the item
        /// or is rate limited, and the outbox goes on to the next transport. It's a safety net for a transport that
        /// never answers, which would otherwise hold back every later item for its destination: make it longer than
        /// the transports' own time limits, and than the time a transport that paces its sends may hold one back.
        public var sendTimeout: Duration?

        /// The most items the outbox holds for one destination that no transport keeps yet; values below 1 count
        /// as 1.
        ///
        /// Adding an item beyond it pushes out the least urgent, the oldest first, which fails as evicted. That may be
        /// the new item itself, when it's less urgent than all the others. Items a transport keeps, such as those a
        /// server holds, only wait for their receipts: they don't count, and they're never pushed out.
        public var maximumItemsPerDestination: Int

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - backoff: How long to wait before trying an item again that no transport has accepted.
        ///   - maximumAttempts: How many times the transports may refuse an item before it fails.
        ///   - lifetime: How long after it's added an item may go undelivered; 7 days by default.
        ///   - redeliveryDelay: How long after a transport that keeps items accepts one, without a delivery receipt,
        ///     the outbox sends it once more; nil, the default, never does.
        ///   - fallbackDelay: How long to wait for a delivery receipt after a transport that doesn't keep items takes
        ///     one, before sending it through a transport that does.
        ///   - sendTimeout: How long a transport may take to answer a send before the outbox cancels it; 5 minutes by
        ///     default, and nil waits however long it takes.
        ///   - maximumItemsPerDestination: The most items the outbox holds for one destination that no transport
        ///     keeps yet.
        public init(
            backoff: Backoff = Backoff(),
            maximumAttempts: Int = 10,
            lifetime: Duration = .seconds(7 * 86_400),
            redeliveryDelay: Duration? = nil,
            fallbackDelay: Duration = .seconds(30),
            sendTimeout: Duration? = .seconds(300),
            maximumItemsPerDestination: Int = 1_000
        ) {
            self.backoff = backoff
            self.maximumAttempts = maximumAttempts
            self.lifetime = lifetime
            self.redeliveryDelay = redeliveryDelay
            self.fallbackDelay = fallbackDelay
            self.sendTimeout = sendTimeout
            self.maximumItemsPerDestination = maximumItemsPerDestination
        }

        /// Ten refusals with a backoff from one second up to five minutes, a week to deliver, a fallback after 30
        /// seconds, no redelivery, five minutes for a transport to answer, and up to 1,000 items waiting for each
        /// destination.
        public static let standard = Policy()
    }

    /// How long to wait before trying an item again: exponential backoff with jitter.
    ///
    /// The waits grow from ``initialDelay`` by ``multiplier`` up to ``maximumDelay``, and ``jitter`` makes each one
    /// random, so that many items, or many devices, failing together don't all try again together.
    public struct Backoff: Sendable, Hashable {
        /// The wait before the first retry, before jitter.
        public var initialDelay: Duration

        /// The longest the waits grow to, before jitter.
        public var maximumDelay: Duration

        /// How much longer each wait is than the one before; values below 1 count as 1.
        public var multiplier: Double

        /// How much of each wait is random, from 0 to 1.
        ///
        /// At 0 the outbox waits exactly the backoff; at 1, anywhere from no time up to the backoff; at 0.5, from
        /// half the backoff up to all of it.
        public var jitter: Double

        /// Creates a backoff.
        ///
        /// - Parameters:
        ///   - initialDelay: The wait before the first retry, before jitter.
        ///   - maximumDelay: The longest the waits grow to, before jitter.
        ///   - multiplier: How much longer each wait is than the one before.
        ///   - jitter: How much of each wait is random, from 0 (none) to 1 (all of it).
        public init(
            initialDelay: Duration = .seconds(1),
            maximumDelay: Duration = .seconds(300),
            multiplier: Double = 2,
            jitter: Double = 0.5
        ) {
            self.initialDelay = initialDelay
            self.maximumDelay = maximumDelay
            self.multiplier = multiplier
            self.jitter = jitter
        }

        /// The wait before retry number `retry` (1 for the first), with jitter applied.
        ///
        /// - Parameters:
        ///   - retry: Which retry this is, from 1.
        ///   - randomUnit: A random number from 0 up to 1: 0 keeps the whole backoff, and values towards 1 take away up
        ///     to ``jitter`` of it.
        func delay(beforeRetry retry: Int, randomUnit: Double) -> Duration {
            let initial = max(0, initialDelay.timeInterval)
            guard initial > 0 else { return .zero }
            let ceiling = max(0, maximumDelay.timeInterval)
            let growth = multiplier.isFinite ? max(1, multiplier) : 1
            var seconds = initial * pow(growth, Double(max(0, retry - 1)))
            if !seconds.isFinite || seconds > ceiling {
                seconds = ceiling
            }
            let spread = jitter.isFinite ? min(1, max(0, jitter)) : 0
            let unit = randomUnit.isFinite ? min(1, max(0, randomUnit)) : 0
            seconds *= 1 - spread * unit
            return .seconds(max(0, seconds))
        }
    }
}

extension Duration {
    /// The duration in seconds, as a floating-point number for date arithmetic.
    var timeInterval: TimeInterval {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
