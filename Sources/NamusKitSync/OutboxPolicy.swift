import Foundation

extension Outbox {
    /// When the outbox sends an item again, and when it gives up on it.
    ///
    /// Until a transport accepts an item, the outbox tries it again after each refusal, waiting longer every time
    /// (``backoff``), until the transports have refused it ``maximumAttempts`` times. Once a transport has accepted
    /// it, the outbox doesn't send it again, with two exceptions:
    ///
    /// - A transport that doesn't keep what it accepts, such as a direct link, is backed up: when no delivery receipt
    ///   comes within ``fallbackDelay``, the item goes through a transport that keeps it.
    /// - With a ``redeliveryDelay``, an item a transport keeps but no delivery receipt comes for that long is sent once
    ///   more, for a transport that drops what it holds after a while.
    ///
    /// An item that isn't delivered within ``expiry`` of being added fails as expired, accepted or not.
    ///
    /// ```swift
    /// // The server keeps items for 7 days: send one more copy after 6, and give up after 13.
    /// let policy = Outbox.Policy(expiry: .seconds(13 * 86_400), redeliveryDelay: .seconds(6 * 86_400))
    /// ```
    public struct Policy: Sendable, Hashable {
        /// How long to wait before trying an item again that no transport has accepted.
        public var backoff: Backoff

        /// How many times the transports may refuse an item before it fails as refused; values below 1 count as 1.
        ///
        /// A rate-limited send doesn't count, nor does a try that found no transport able to carry the item: those
        /// wait, and the item fails only when it expires.
        public var maximumAttempts: Int

        /// How long after it's added an item may go undelivered before it fails as expired.
        public var expiry: Duration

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

        /// The most items the outbox holds for one destination; values below 1 count as 1.
        ///
        /// Adding an item beyond it pushes out the least urgent of the others, the oldest first, which fails as
        /// evicted.
        public var maximumItemsPerDestination: Int

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - backoff: How long to wait before trying an item again that no transport has accepted.
        ///   - maximumAttempts: How many times the transports may refuse an item before it fails.
        ///   - expiry: How long after it's added an item may go undelivered; 7 days by default.
        ///   - redeliveryDelay: How long after a transport that keeps items accepts one, without a delivery receipt,
        ///     the outbox sends it once more; nil, the default, never does.
        ///   - fallbackDelay: How long to wait for a delivery receipt after a transport that doesn't keep items takes
        ///     one, before sending it through a transport that does.
        ///   - maximumItemsPerDestination: The most items the outbox holds for one destination.
        public init(
            backoff: Backoff = Backoff(),
            maximumAttempts: Int = 10,
            expiry: Duration = .seconds(7 * 86_400),
            redeliveryDelay: Duration? = nil,
            fallbackDelay: Duration = .seconds(30),
            maximumItemsPerDestination: Int = 1_000
        ) {
            self.backoff = backoff
            self.maximumAttempts = maximumAttempts
            self.expiry = expiry
            self.redeliveryDelay = redeliveryDelay
            self.fallbackDelay = fallbackDelay
            self.maximumItemsPerDestination = maximumItemsPerDestination
        }

        /// Ten attempts with a backoff from one second up to five minutes, a week to deliver, a fallback after 30
        /// seconds, no redelivery, and up to 1,000 items for each destination.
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

    /// How fast the outbox sends: a token bucket shared by all its items.
    ///
    /// The budget starts full, with ``burst`` sends that can go at once, and refills by ``perSecond`` sends each
    /// second, never above the burst. Each try at sending an item takes one send from it; a try that finds no
    /// transport able to carry the item gives it back. When more items are ready than the budget lets through, the
    /// most urgent go first, and a priority can leave part of the budget for more urgent items, so that a message
    /// someone just wrote goes at once even while a backlog drains.
    ///
    /// Servers often count writes per network address, which other devices behind the same address share, so give the
    /// outbox less than a server allows. When a transport answers that it's rate limited, the budget empties, and
    /// sends go on at its steady rate.
    ///
    /// ```swift
    /// // The server takes 60 writes at once, then 3 a second, per address: keep to half.
    /// let budget = Outbox.Budget(burst: 30, perSecond: 1.5, reserves: [.normal: 5, .low: 10])
    /// ```
    public struct Budget: Sendable, Hashable {
        /// How many sends can go at once when the budget is full.
        public let burst: Int

        /// How many sends the budget refills by each second.
        public let perSecond: Double

        /// How many sends each priority leaves in the budget for more urgent items. With `[.low: 10]`, a low-priority
        /// item goes only while more than 10 sends are left.
        ///
        /// A reserve for ``Priority/high`` is ignored, and one as large as the burst counts as one less, so every
        /// priority can still go.
        public let reserves: [Priority: Int]

        /// Creates a budget.
        ///
        /// - Parameters:
        ///   - burst: How many sends can go at once when the budget is full; at least 1.
        ///   - perSecond: How many sends the budget refills by each second; more than 0.
        ///   - reserves: How many sends each priority leaves for more urgent items.
        public init(burst: Int, perSecond: Double, reserves: [Priority: Int] = [:]) {
            precondition(burst >= 1, "A budget needs a burst of at least one send.")
            precondition(perSecond > 0 && perSecond.isFinite, "A budget needs a positive, finite refill rate.")
            self.burst = burst
            self.perSecond = perSecond
            self.reserves = reserves
        }

        /// How many sends `priority` leaves for more urgent items.
        func reserve(for priority: Priority) -> Double {
            guard priority != .high else { return 0 }
            return Double(min(max(0, reserves[priority, default: 0]), burst - 1))
        }
    }
}

extension Duration {
    /// The duration in seconds, as a floating-point number for date and rate arithmetic.
    var timeInterval: TimeInterval {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
